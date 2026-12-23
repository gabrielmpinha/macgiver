import AppKit
import Combine
import Foundation

struct GitHubRelease: Decodable, Identifiable {
    let tagName: String
    let name: String?
    let htmlURL: URL
    let publishedAt: Date
    let body: String?
    let assets: [Asset]

    var id: String { tagName }
    var version: String { String(tagName.drop(while: { !$0.isNumber })) }
    var downloadURL: URL? {
        assets.first { $0.name.lowercased().hasSuffix(".dmg") }?.browserDownloadURL
    }

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case htmlURL = "html_url"
        case publishedAt = "published_at"
        case body
        case assets
    }

    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: URL

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }
}

@MainActor
final class GitHubReleaseChecker: ObservableObject {
    static let automaticChecksKey = "updates.checkAutomatically"
    private static let checkInterval: Duration = .seconds(24 * 60 * 60)

    @Published private(set) var latestRelease: GitHubRelease?
    @Published private(set) var isChecking = false
    @Published private(set) var errorMessage: String?
    @Published var checksAutomatically: Bool {
        didSet {
            defaults.set(checksAutomatically, forKey: Self.automaticChecksKey)
            scheduleAutomaticChecks()
        }
    }

    private let defaults: UserDefaults
    private var automaticChecks: Task<Void, Never>?
    private var lastCheck: Date?
    /// Opening the page during an automatic check makes its failure worth showing.
    private var isQuiet = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        checksAutomatically = defaults.object(forKey: Self.automaticChecksKey) as? Bool ?? true
    }

    deinit { automaticChecks?.cancel() }

    var updateAvailable: Bool {
        guard let latestRelease else { return false }
        return Self.isVersion(latestRelease.version, newerThan: AppMetadata.version)
    }

    func scheduleAutomaticChecks() {
        automaticChecks?.cancel()
        guard checksAutomatically else { return }
        automaticChecks = Task { [weak self] in
            while !Task.isCancelled {
                await self?.check(isAutomatic: true)
                do { try await Task.sleep(for: Self.checkInterval) } catch { return }
            }
        }
    }

    func checkIfNeeded() async {
        if latestRelease != nil, let lastCheck, abs(lastCheck.timeIntervalSinceNow) < 5 * 60 { return }
        await check()
    }

    /// A failed automatic check stays quiet; the next one may succeed.
    func check(isAutomatic: Bool = false) async {
        guard !isChecking else {
            if !isAutomatic { isQuiet = false }
            return
        }
        isChecking = true
        isQuiet = isAutomatic
        if !isAutomatic { errorMessage = nil }
        defer { isChecking = false }

        do {
            var request = URLRequest(url: URL(string: "https://api.github.com/repos/gabrielmpinha/macgiver/releases/latest")!)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("MacGiver", forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 20
            let (data, response) = try await URLSession.shared.data(for: request)
            latestRelease = try Self.decode(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
            lastCheck = Date()
            errorMessage = nil
        } catch {
            guard !isQuiet, !Task.isCancelled else { return }
            errorMessage = (error as? ReleaseCheckError)?.errorDescription
                ?? String(localized: "Could not check GitHub for updates. Check your internet connection and try again.")
        }
    }

    static func decode(_ data: Data, status: Int) throws -> GitHubRelease {
        switch status {
        case 200..<300: break
        case 403, 429: throw ReleaseCheckError.rateLimited
        default: throw ReleaseCheckError.unexpectedResponse
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let release = try? decoder.decode(GitHubRelease.self, from: data) else {
            throw ReleaseCheckError.unexpectedResponse
        }
        return release
    }

    func downloadLatestRelease() {
        guard let release = latestRelease else { return }
        NSWorkspace.shared.open(release.downloadURL ?? release.htmlURL)
    }

    func openReleasePage() {
        guard let latestRelease else { return }
        NSWorkspace.shared.open(latestRelease.htmlURL)
    }

    static func isVersion(_ candidate: String, newerThan installed: String) -> Bool {
        func components(_ version: String) -> [Int]? {
            let values = version.split(separator: ".").map { part -> Int? in
                Int(part.prefix(while: \.isNumber))
            }
            guard !values.isEmpty, values.allSatisfy({ $0 != nil }) else { return nil }
            return values.compactMap { $0 }
        }

        guard let candidateParts = components(candidate), let installedParts = components(installed) else { return false }
        for index in 0..<max(candidateParts.count, installedParts.count) {
            let candidateValue = index < candidateParts.count ? candidateParts[index] : 0
            let installedValue = index < installedParts.count ? installedParts[index] : 0
            if candidateValue != installedValue { return candidateValue > installedValue }
        }
        return false
    }

    enum ReleaseCheckError: LocalizedError {
        case rateLimited
        case unexpectedResponse

        var errorDescription: String? {
            switch self {
            case .rateLimited: String(localized: "GitHub is limiting requests from this network. Try again later.")
            case .unexpectedResponse: String(localized: "GitHub returned an unexpected response. Try again later.")
            }
        }
    }
}
