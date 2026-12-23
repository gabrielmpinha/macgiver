import AppKit
import Carbon
import IOKit.hidsystem
import Observation

enum NotchMusicPlayer: String, CaseIterable, Sendable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"

    var name: String {
        switch self {
        case .music: "Apple Music"
        case .spotify: "Spotify"
        }
    }

    // The installed Music and Spotify scripting dictionaries use the same
    // command IDs with different event classes.
    var eventClass: AEEventClass {
        switch self {
        case .music: 0x686f6f6b // hook
        case .spotify: 0x73706679 // spfy
        }
    }
}

enum NotchPlaybackCommand: AEEventID, CaseIterable, Sendable {
    case previous = 0x50726576 // Prev
    case playPause = 0x506c5073 // PlPs
    case next = 0x4e657874 // Next
}

enum NotchMediaSource: String, CaseIterable, Identifiable, Sendable {
    case automatic
    case system
    case safari
    case music
    case spotify

    var id: Self { self }

    var player: NotchMusicPlayer? {
        switch self {
        case .music: .music
        case .spotify: .spotify
        default: nil
        }
    }

    var bundleID: String? {
        self == .safari ? "com.apple.Safari" : player?.rawValue
    }
}

@MainActor
@Observable
final class NotchPlayback {
    enum Access {
        case ready
        case automation
        case safariJavaScript
    }

    private(set) var sources: [NotchMediaSource] = [.automatic, .system]
    private(set) var selected: NotchMediaSource = .system
    private(set) var details: NotchMediaDetails?
    private(set) var isSending = false
    private(set) var access: Access = .ready
    private(set) var message: String?
    private var selection: NotchMediaSource?
    var chosenSource: NotchMediaSource { selection ?? .automatic }
    private var lastQuery: ContinuousClock.Instant?
    private var isRefreshing = false
    private var generation: UInt64 = 0

    func refresh(force: Bool = false) {
        let running = NotchMediaSource.allCases.compactMap { source -> Target? in
            guard let id = source.bundleID,
                  let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first
            else { return nil }
            return Target(source: source, process: app.processIdentifier)
        }
        let available = [.automatic, .system] + running.map(\.source)
        if sources != available { sources = available }
        if let selection, !available.contains(selection) { selectSource(.automatic) }
        let time = ContinuousClock.now
        guard !isSending, !isRefreshing,
              force || lastQuery.map({ $0.duration(to: time) >= .milliseconds(900) }) != false else { return }
        lastQuery = time
        isRefreshing = true
        let selection = selection
        let previousSource = selected
        let previousDetails = details
        let version = generation

        Task { [weak self] in
            let result = await Task.detached {
                Self.read(running, selection: selection, previousSource: previousSource, previous: previousDetails)
            }.value
            guard let self else { return }
            self.isRefreshing = false
            guard self.generation == version, !self.isSending else {
                self.refresh(force: true)
                return
            }
            self.selected = result.source
            self.details = result.details
            self.access = result.access
        }
    }

    func selectSource(_ source: NotchMediaSource) {
        generation &+= 1
        selection = source == .automatic ? nil : source
        selected = source == .automatic ? .system : source
        details = nil
        access = .ready
        message = nil
        refresh(force: true)
    }

    func connect() {
        guard !isSending, let process = currentProcess() else { return }
        let source = selected
        isSending = true
        message = nil
        Task { [weak self] in
            let granted = await Task.detached { MediaAppleEvents.authorized(process, prompting: true) }.value
            guard let self else { return }
            self.isSending = false
            if self.selected == source, !granted {
                self.message = String(localized: "Allow media control in Privacy & Security → Automation.")
            }
            self.refresh(force: true)
        }
    }

    func send(_ command: NotchPlaybackCommand) {
        guard !isSending else { return }
        if selected == .system || (selected == .safari && details == nil) {
            sendSystem(command)
        } else {
            perform(.transport(command))
        }
    }

    func seek(_ position: Double, identity: String) {
        guard let details, details.identity == identity, let duration = details.duration,
              duration.isFinite, duration > 0, position.isFinite else { return }
        perform(.seek(min(duration, max(0, position))))
    }

    private func perform(_ action: NotchMediaAction) {
        guard !isSending, let process = currentProcess() else { return }
        let source = selected
        let media = details
        generation &+= 1
        isSending = true
        message = nil
        Task { [weak self] in
            let result = await Task.detached { Self.control(action, source: source, process: process, media: media) }.value
            guard let self else { return }
            self.isSending = false
            if source == self.selected {
                switch result {
                case .changed(let value):
                    if let value { self.details = value }
                case .system(let command):
                    self.sendSystem(command)
                case .denied:
                    self.message = String(localized: "Allow media control in Privacy & Security → Automation.")
                case .failed:
                    self.message = String(localized: "Playback command failed.")
                }
            }
            self.refresh(force: true)
        }
    }

    private func currentProcess() -> pid_t? {
        selected.bundleID.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first?.processIdentifier }
    }

    private func sendSystem(_ command: NotchPlaybackCommand) {
        guard CGPreflightPostEventAccess() || CGRequestPostEventAccess() else {
            message = String(localized: "Allow media keys in Privacy & Security → Accessibility.")
            return
        }
        message = nil
        let key = switch command {
        case .previous: NX_KEYTYPE_REWIND
        case .playPause: NX_KEYTYPE_PLAY
        case .next: NX_KEYTYPE_FAST
        }
        for state in [0x0A, 0x0B] {
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                          modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                                          timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                                          data1: (Int(key) << 16) | (state << 8), data2: -1)?.cgEvent
            // Lock Keyboard blocks media keys, but not MacGiver's own buttons.
            event?.setIntegerValueField(.eventSourceUserData, value: KeyboardBlocker.ownEventMarker)
            event?.post(tap: .cghidEventTap)
        }
    }

    private struct Target: Sendable {
        let source: NotchMediaSource
        let process: pid_t
    }

    private struct Reading: Sendable {
        var source: NotchMediaSource = .system
        var details: NotchMediaDetails?
        var access: Access = .ready
    }

    private enum ControlResult: Sendable {
        case changed(NotchMediaDetails?)
        case system(NotchPlaybackCommand)
        case denied
        case failed
    }

    nonisolated private static func read(_ running: [Target], selection: NotchMediaSource?,
                                         previousSource: NotchMediaSource, previous: NotchMediaDetails?) -> Reading {
        var paused: Reading?
        for target in running where selection == nil || target.source == selection {
            guard MediaAppleEvents.authorized(target.process, prompting: false) else {
                if selection != nil { return Reading(source: target.source, access: .automation) }
                continue
            }
            do {
                let prior = target.source == previousSource ? previous : nil
                let details: NotchMediaDetails?
                if target.source == .safari {
                    details = try SafariMediaDetails.current(process: target.process, previous: prior?.safariTab)
                } else if let player = target.source.player {
                    details = try NativeMediaDetails.current(player, process: target.process, previous: prior)
                } else {
                    details = nil
                }
                guard let details else { continue }
                let reading = Reading(source: target.source, details: details)
                if details.isPlaying || selection != nil { return reading }
                if target.source == previousSource, details.identity == previous?.identity { paused = reading }
            } catch NotchMediaFailure.safariJavaScript {
                if selection != nil { return Reading(source: target.source, access: .safariJavaScript) }
            } catch {
                continue
            }
        }
        return paused ?? Reading(source: selection ?? .system)
    }

    nonisolated private static func control(_ action: NotchMediaAction, source: NotchMediaSource, process: pid_t,
                                            media: NotchMediaDetails?) -> ControlResult {
        do {
            if source == .safari, let media {
                if let value = try SafariMediaDetails.perform(action, session: media, process: process) {
                    return .changed(value)
                }
                if case .transport(let command) = action { return .system(command) }
                return .failed
            }

            guard let player = source.player else { return .failed }
            switch action {
            case .transport(let command):
                if let error = send(command, to: player, processID: process) {
                    return error == -1743 ? .denied : .failed
                }
            case .seek(let position):
                guard let media, let current = try NativeMediaDetails.current(player, process: process, previous: media),
                      media.identity == current.identity else { return .failed }
                try NativeMediaDetails.seek(position, process: process)
            }
            return .changed(nil)
        } catch NotchMediaFailure.appleEvent(let error) where error == -1743 {
            return .denied
        } catch {
            return .failed
        }
    }

    nonisolated static func send(_ command: NotchPlaybackCommand, to player: NotchMusicPlayer,
                                         processID: pid_t) -> Int? {
        // Address the running process so a click never launches a quit player.
        let event = NSAppleEventDescriptor(
            eventClass: player.eventClass, eventID: command.rawValue,
            targetDescriptor: NSAppleEventDescriptor(processIdentifier: processID),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
        )
        do {
            let reply = try event.sendEvent(options: [.waitForReply, .canInteract], timeout: 60)
            let error = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value ?? 0
            return error == 0 ? nil : Int(error)
        } catch {
            return (error as NSError).code
        }
    }
}
