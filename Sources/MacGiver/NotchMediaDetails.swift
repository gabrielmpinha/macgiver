import AppKit
import Carbon

struct NotchMediaDetails: Sendable {
    let identity: String
    let title: String
    let subtitle: String
    let artworkURL: URL?
    let artworkData: Data?
    let elapsed: Double
    let duration: Double?
    let isPlaying: Bool
    let safariTab: SafariMediaTab?
}

struct SafariMediaTab: Equatable, Sendable {
    let window: Int
    let index: Int?
}

enum NotchMediaAction: Sendable {
    case transport(NotchPlaybackCommand)
    case seek(Double)
}

enum NotchMediaFailure: Error {
    case appleEvent(Int)
    case safariJavaScript
    case noMedia
}

enum MediaAppleEvents {
    static func code(_ value: String) -> OSType {
        value.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    static func authorized(_ process: pid_t, prompting: Bool) -> Bool {
        let target = NSAppleEventDescriptor(processIdentifier: process)
        return AEDeterminePermissionToAutomateTarget(
            target.aeDesc, AEEventClass(typeWildCard), AEEventID(typeWildCard), prompting
        ) == noErr
    }

    static func request(_ eventClass: AEEventClass, _ eventID: AEEventID, to process: pid_t,
                        direct: NSAppleEventDescriptor? = nil,
                        parameters: [AEKeyword: NSAppleEventDescriptor] = [:],
                        prompting: Bool = false) throws -> NSAppleEventDescriptor? {
        let event = NSAppleEventDescriptor(
            eventClass: eventClass, eventID: eventID,
            targetDescriptor: NSAppleEventDescriptor(processIdentifier: process),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
        )
        if let direct { event.setParam(direct, forKeyword: AEKeyword(keyDirectObject)) }
        for (key, descriptor) in parameters { event.setParam(descriptor, forKeyword: key) }
        let options: NSAppleEventDescriptor.SendOptions = prompting ? [.waitForReply, .canInteract] : [.waitForReply, .neverInteract]
        let reply: NSAppleEventDescriptor
        do {
            reply = try event.sendEvent(options: options, timeout: prompting ? 60 : 1)
        } catch {
            throw NotchMediaFailure.appleEvent((error as NSError).code)
        }
        let error = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value ?? 0
        guard error == 0 else { throw NotchMediaFailure.appleEvent(Int(error)) }
        return reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))
    }

    static func get(_ specifier: NSAppleEventDescriptor, from process: pid_t) throws -> NSAppleEventDescriptor? {
        try request(AEEventClass(kAECoreSuite), AEEventID(kAEGetData), to: process, direct: specifier)
    }

    static func property(_ name: String, of container: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        object(typeProperty, form: OSType(formPropertyID), key: .init(typeCode: code(name)), container: container)
    }

    static func element(_ type: String, at index: Int, of container: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        object(code(type), form: OSType(formAbsolutePosition), key: .init(int32: Int32(index)), container: container)
    }

    static func elements(_ type: String, of container: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        object(code(type), form: OSType(formAbsolutePosition), key: .init(enumCode: OSType(kAEAll)), container: container)
    }

    private static func object(_ type: OSType, form: OSType, key: NSAppleEventDescriptor,
                               container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(.init(typeCode: type), forKeyword: AEKeyword(keyAEDesiredClass))
        record.setDescriptor(.init(enumCode: form), forKeyword: AEKeyword(keyAEKeyForm))
        record.setDescriptor(key, forKeyword: AEKeyword(keyAEKeyData))
        record.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        return record.coerce(toDescriptorType: typeObjectSpecifier) ?? record
    }
}

enum SafariMediaDetails {
    private struct Request: Encodable {
        let command: String?
        let position: Double?
        let identity: String?
    }

    private struct Response: Decodable {
        let identity: String
        let title: String
        let subtitle: String
        let artworkURL: String?
        let elapsed: Double
        let duration: Double?
        let isPlaying: Bool
    }

    private static let script = Bundle.main.url(forResource: "NotchSafariMedia", withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    static func current(process: pid_t, previous: SafariMediaTab?) throws -> NotchMediaDetails? {
        let front = SafariMediaTab(window: 1, index: nil)
        let request = Request(command: nil, position: nil, identity: nil)
        var paused: NotchMediaDetails?
        for tab in previous.flatMap({ $0 == front ? nil : [$0, front] }) ?? [front] {
            if let session = try evaluate(request, tab: tab, process: process) {
                if session.isPlaying { return session }
                if paused == nil { paused = session }
            }
        }

        // Inspect YouTube tabs in other windows without executing scripts on
        // unrelated background sites.
        let windows = try MediaAppleEvents.get(MediaAppleEvents.elements("cwin"), from: process)
        guard let count = windows?.numberOfItems, count > 0 else { return paused }
        var remaining = 8
        for window in 1...min(count, 6) {
            let container = MediaAppleEvents.element("cwin", at: window)
            let urls = try? MediaAppleEvents.get(
                MediaAppleEvents.property("pURL", of: MediaAppleEvents.elements("bTab", of: container)),
                from: process
            )
            guard let urls, urls.numberOfItems > 0 else { continue }
            for index in 1...urls.numberOfItems {
                guard let location = urls.atIndex(index)?.stringValue, isYouTube(location) else { continue }
                let tab = SafariMediaTab(window: window, index: index)
                guard tab != previous else { continue }
                remaining -= 1
                if let session = try evaluate(request, tab: tab, process: process) {
                    if session.isPlaying { return session }
                    if paused == nil { paused = session }
                }
                if remaining == 0 { return paused }
            }
        }
        return paused
    }

    static func perform(_ action: NotchMediaAction, session: NotchMediaDetails, process: pid_t) throws -> NotchMediaDetails? {
        guard let tab = session.safariTab else { return nil }
        let request: Request
        switch action {
        case .transport(let command):
            let name = switch command {
            case .previous: "previous"
            case .playPause: "playPause"
            case .next: "next"
            }
            request = Request(command: name, position: nil, identity: session.identity)
        case .seek(let position):
            request = Request(command: "seek", position: position, identity: session.identity)
        }
        return try evaluate(request, tab: tab, process: process)
    }

    private static func evaluate(_ request: Request, tab: SafariMediaTab, process: pid_t) throws -> NotchMediaDetails? {
        guard let script, let json = try? JSONEncoder().encode(request) else { return nil }
        let source = script.replacingOccurrences(of: "__MACGIVER_REQUEST__", with: String(decoding: json, as: UTF8.self))
        let window = MediaAppleEvents.element("cwin", at: tab.window)
        let target = tab.index.map { MediaAppleEvents.element("bTab", at: $0, of: window) }
            ?? MediaAppleEvents.property("cTab", of: window)
        let reply: NSAppleEventDescriptor?
        do {
            reply = try MediaAppleEvents.request(MediaAppleEvents.code("sfri"), MediaAppleEvents.code("dojs"),
                                                to: process, direct: .init(string: source),
                                                parameters: [MediaAppleEvents.code("dcnm"): target])
        } catch NotchMediaFailure.appleEvent(let code) where code == -10000 {
            throw NotchMediaFailure.safariJavaScript
        } catch NotchMediaFailure.appleEvent(let code) where code == -1728 {
            return nil
        }
        guard let string = reply?.stringValue, let data = string.data(using: .utf8),
              let response = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        return NotchMediaDetails(identity: response.identity, title: response.title, subtitle: response.subtitle,
                                 artworkURL: response.artworkURL.flatMap(approvedArtwork), artworkData: nil,
                                 elapsed: response.elapsed, duration: response.duration,
                                 isPlaying: response.isPlaying, safariTab: tab)
    }

    private static func isYouTube(_ address: String) -> Bool {
        guard let url = URL(string: address), url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return host == "youtube.com" || host.hasSuffix(".youtube.com")
    }
}

enum NativeMediaDetails {
    static func current(_ player: NotchMusicPlayer, process: pid_t, previous: NotchMediaDetails?) throws -> NotchMediaDetails? {
        let track = MediaAppleEvents.property("pTrk")
        func trackValue(_ name: String) throws -> NSAppleEventDescriptor? {
            try MediaAppleEvents.get(MediaAppleEvents.property(name, of: track), from: process)
        }
        guard let title = try trackValue("pnam")?.stringValue, !title.isEmpty else { return nil }
        let subtitle = try trackValue("pArt")?.stringValue ?? player.name
        let identity = "\(title)\u{1f}\(subtitle)"
        let elapsed = try MediaAppleEvents.get(MediaAppleEvents.property("pPos"), from: process)?.doubleValue ?? 0
        let rawDuration = try trackValue("pDur")?.doubleValue ?? 0
        let duration = rawDuration / (player == .spotify ? 1000 : 1)
        let state = try MediaAppleEvents.get(MediaAppleEvents.property("pPlS"), from: process)?.enumCodeValue

        var artworkURL = previous?.identity == identity ? previous?.artworkURL : nil
        var artworkData = previous?.identity == identity ? previous?.artworkData : nil
        if previous?.identity != identity {
            if player == .spotify {
                artworkURL = (try? trackValue("aUrl")?.stringValue).flatMap(approvedArtwork)
            } else {
                let artwork = MediaAppleEvents.element("cArt", at: 1, of: track)
                let raw = try? MediaAppleEvents.get(MediaAppleEvents.property("pRaw", of: artwork), from: process)?.data
                if let raw, raw.count <= 5_000_000 { artworkData = raw }
            }
        }
        return NotchMediaDetails(identity: identity, title: title, subtitle: subtitle,
                                 artworkURL: artworkURL, artworkData: artworkData,
                                 elapsed: elapsed, duration: duration > 0 ? duration : nil,
                                 isPlaying: state == MediaAppleEvents.code("kPSP"), safariTab: nil)
    }

    static func seek(_ position: Double, process: pid_t) throws {
        _ = try MediaAppleEvents.request(AEEventClass(kAECoreSuite), AEEventID(kAESetData), to: process,
                                         direct: MediaAppleEvents.property("pPos"),
                                         parameters: [AEKeyword(keyAEData): .init(double: position)])
    }
}

private func approvedArtwork(_ address: String) -> URL? {
    guard let url = URL(string: address), url.scheme == "https", url.host != nil,
          url.user == nil, url.password == nil else { return nil }
    return url
}
