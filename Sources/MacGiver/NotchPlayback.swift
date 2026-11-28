import AppKit
import Carbon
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

@MainActor
@Observable
final class NotchPlayback {
    private(set) var players: [NotchMusicPlayer] = []
    private(set) var selected: NotchMusicPlayer?
    private(set) var isSending = false
    private(set) var message: String?

    func refresh() {
        let running = NotchMusicPlayer.allCases.filter {
            !NSRunningApplication.runningApplications(withBundleIdentifier: $0.rawValue).isEmpty
        }
        if players != running { players = running }
        if let selected, running.contains(selected) { return }
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            .flatMap(NotchMusicPlayer.init(rawValue:))
        select(running.first { $0 == frontmost } ?? running.first)
    }

    func select(_ player: NotchMusicPlayer?) {
        guard selected != player else { return }
        selected = player
        message = nil
    }

    func send(_ command: NotchPlaybackCommand) {
        guard !isSending, let player = selected,
              let target = NSRunningApplication.runningApplications(withBundleIdentifier: player.rawValue).first
        else {
            refresh()
            return
        }
        let processID = target.processIdentifier
        isSending = true
        message = nil

        Task { [weak self] in
            let error = await Task.detached {
                Self.send(command, to: player, processID: processID)
            }.value
            guard let self else { return }
            self.isSending = false
            self.refresh()
            guard self.selected == player, let error else { return }
            self.message = error == -1743
                ? String(localized: "Allow music control in Privacy & Security → Automation.")
                : String(localized: "Playback command failed.")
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
