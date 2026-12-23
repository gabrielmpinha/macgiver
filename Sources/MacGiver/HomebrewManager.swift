import AppKit
import Combine
import Foundation

enum HomebrewPackageKind: String, CaseIterable, Identifiable, Equatable {
    case formula
    case cask

    var id: String { rawValue }
    var commandFlag: String { self == .formula ? "--formula" : "--cask" }
    var title: String { self == .formula ? String(localized: "Formula") : String(localized: "App") }
}

struct HomebrewPackage: Identifiable, Hashable {
    let name: String
    let installedVersion: String
    let latestVersion: String?
    let kind: HomebrewPackageKind
    /// Includes the tap when Homebrew needs it to identify the package.
    var fullName: String
    /// Homebrew refuses to upgrade a pinned formula.
    var isPinned = false

    var id: String { "\(kind.rawValue):\(name)" }
    var isOutdated: Bool { latestVersion != nil && !isPinned }
}

@MainActor
final class HomebrewManager: ObservableObject {
    @Published private(set) var packages: [HomebrewPackage] = []
    @Published private(set) var isAvailable = false
    @Published private(set) var isLoaded = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var runningPackageID: String?
    @Published private(set) var batchProgressMessage: String?
    @Published private(set) var isBatchRunning = false
    @Published private(set) var isCancelling = false
    @Published private(set) var terminalRetryPackages: [HomebrewPackage] = []
    @Published private(set) var logText = ""
    @Published private(set) var statusMessage: String?
    @Published private(set) var errorMessage: String?

    private let executable: URL?
    private var cancellationRequested = false
    private var activeCommand: HomebrewCommand?

    var isOperationRunning: Bool {
        isRefreshing || isModifyingPackages
    }

    /// Interrupting these operations can leave a package half installed.
    var isModifyingPackages: Bool { isBatchRunning || runningPackageID != nil }

    var outdatedCount: Int { packages.filter(\.isOutdated).count }

    init(executable: URL? = HomebrewManager.findBrew()) {
        self.executable = executable
        isAvailable = executable != nil
    }

    /// Opening the page lists what Homebrew already knows. An explicit refresh
    /// also downloads the current package index, which takes longer.
    func refresh(updatingIndex: Bool = false) async {
        guard executable != nil else {
            isAvailable = false
            return
        }
        guard !isOperationRunning else { return }

        beginOperation()
        isRefreshing = true
        errorMessage = nil
        statusMessage = nil
        defer {
            isRefreshing = false
            endOperation()
        }

        do {
            var indexUpdated = true
            if updatingIndex {
                do {
                    _ = try await runCommand(arguments: ["update", "--quiet"])
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    indexUpdated = false
                }
            }
            try await loadPackages()
            if !indexUpdated {
                errorMessage = String(localized: "Could not download the latest package index. Showing known updates.")
            } else if updatingIndex {
                statusMessage = String(localized: "Packages refreshed")
            }
        } catch is CancellationError {
            // Leaving the page cancels a refresh; there is nothing to report.
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func upgrade(_ package: HomebrewPackage) async {
        await upgrade([package])
    }

    func upgrade(_ selectedPackages: [HomebrewPackage]) async {
        let outdatedPackages = selectedPackages.filter(\.isOutdated)
        guard !outdatedPackages.isEmpty, !isOperationRunning else { return }

        beginOperation()
        isBatchRunning = true
        terminalRetryPackages = []
        statusMessage = nil
        errorMessage = nil
        logText = ""
        appendLog(String(localized: "Starting update of \(outdatedPackages.count) packages…") + "\n")
        defer {
            isBatchRunning = false
            runningPackageID = nil
            batchProgressMessage = nil
            endOperation()
        }

        var failedPackages: [HomebrewPackage] = []
        var wasCancelled = false
        for (index, package) in outdatedPackages.enumerated() {
            do {
                try checkForCancellation()
                runningPackageID = package.id
                batchProgressMessage = String(localized: "Updating \(index + 1) of \(outdatedPackages.count): \(package.name)")
                appendLog("\n$ brew upgrade \(package.kind.commandFlag) --no-ask \(package.fullName)\n")
                _ = try await run(package, action: .upgrade)
                appendLog("\n✓ \(String(localized: "Updated \(package.name)"))\n")
            } catch is CancellationError {
                wasCancelled = true
                appendLog("\n\(String(localized: "Homebrew operation cancelled."))\n")
                break
            } catch {
                appendLog("\n✕ \(String(localized: "Failed to update \(package.name)"))\n\(error.localizedDescription)\n")
                terminalRetryPackages.append(package)
                failedPackages.append(package)
            }
            runningPackageID = nil
        }

        if !wasCancelled {
            do {
                try await loadPackages()
            } catch is CancellationError {
                wasCancelled = true
                appendLog("\n\(String(localized: "Homebrew operation cancelled."))\n")
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        if wasCancelled {
            statusMessage = String(localized: "Homebrew operation cancelled")
        } else if failedPackages.isEmpty {
            statusMessage = String(localized: "All selected updates completed")
            appendLog("\n\(statusMessage ?? "")\n")
        } else {
            statusMessage = String(localized: "Some updates failed")
            errorMessage = String(localized: "Review the operation log for details.")
            appendLog("\n\(statusMessage ?? "")\n")
        }
    }

    func uninstall(_ package: HomebrewPackage) async {
        guard !isOperationRunning else { return }
        beginOperation()
        runningPackageID = package.id
        statusMessage = nil
        errorMessage = nil
        terminalRetryPackages = []
        logText = ""
        appendLog("$ brew uninstall \(package.kind.commandFlag) \(package.name)\n")
        defer {
            runningPackageID = nil
            endOperation()
        }

        do {
            try checkForCancellation()
            _ = try await run(package, action: .uninstall)
            statusMessage = String(localized: "Uninstalled \(package.name)")
            appendLog("\n✓ \(statusMessage ?? "")\n")
            do {
                try await loadPackages()
            } catch is CancellationError {
                statusMessage = String(localized: "Homebrew operation cancelled")
                appendLog("\n\(String(localized: "Homebrew operation cancelled."))\n")
            } catch {
                errorMessage = error.localizedDescription
            }
        } catch is CancellationError {
            statusMessage = String(localized: "Homebrew operation cancelled")
            appendLog("\n\(String(localized: "Homebrew operation cancelled."))\n")
        } catch {
            errorMessage = error.localizedDescription
            appendLog("\n✕ \(error.localizedDescription)\n")
        }
    }

    func cancelCurrentOperation() {
        guard isOperationRunning, !isCancelling else { return }
        cancellationRequested = true
        isCancelling = true
        activeCommand?.cancel()
    }

    func retryUpdateInTerminal(_ package: HomebrewPackage) {
        guard let executable else { return }
        let arguments = [package.kind.commandFlag, "--no-ask", package.fullName]
        let command = ([executable.path, "upgrade"] + arguments).map(Self.shellQuoted).joined(separator: " ")
        let commandURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacGiver-Homebrew-\(UUID().uuidString).command")
        let script = """
        #!/bin/bash
        \(command)
        command_status=$?
        printf '\\nMacGiver update exited with status %s.\\n' "$command_status"
        read -r -p 'Press Return to close this window…' _
        rm -f -- \(Self.shellQuoted(commandURL.path))
        exit "$command_status"
        """

        do {
            try Data(script.utf8).write(to: commandURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: commandURL.path)
            guard NSWorkspace.shared.open(commandURL) else {
                throw HomebrewCommandError.failed(String(localized: "macOS could not open Terminal."))
            }
            appendLog("\n\(String(localized: "Opened Terminal to retry \(package.name)."))\n")
        } catch {
            errorMessage = error.localizedDescription
            appendLog("\n✕ \(error.localizedDescription)\n")
        }
    }

    func clearLog() {
        logText = ""
    }

    private func run(_ package: HomebrewPackage, action: PackageAction) async throws -> String {
        var arguments = [action.command, package.kind.commandFlag]
        if action == .upgrade { arguments.append("--no-ask") }
        arguments.append(package.fullName)
        return try await runCommand(
            arguments: arguments,
            allowAutoUpdate: action == .upgrade,
            mergesErrorOutput: true,
            onOutput: { [weak self] chunk in await self?.appendLog(chunk) }
        )
    }

    private func loadPackages() async throws {
        let formulaOutput = try await runCommand(arguments: ["list", "--formula", "--versions"])
        let caskOutput = try await runCommand(arguments: ["list", "--cask", "--versions"])
        let outdatedOutput = try await runCommand(arguments: ["outdated", "--json=v2"])
        packages = try Self.decodePackages(formulae: formulaOutput, casks: caskOutput, outdated: outdatedOutput)
        isAvailable = true
        isLoaded = true
    }

    private func runCommand(
        arguments: [String],
        allowAutoUpdate: Bool = false,
        mergesErrorOutput: Bool = false,
        onOutput: @escaping @Sendable (String) async -> Void = { _ in }
    ) async throws -> String {
        guard let executable else { throw HomebrewCommandError.failed(String(localized: "Homebrew was not found.")) }
        try checkForCancellation()
        var environment = ProcessInfo.processInfo.environment
        environment["HOMEBREW_NO_ENV_HINTS"] = "1"
        if !allowAutoUpdate { environment["HOMEBREW_NO_AUTO_UPDATE"] = "1" }
        let command = HomebrewCommand(executable: executable, arguments: arguments, environment: environment,
                                      mergesErrorOutput: mergesErrorOutput)
        activeCommand = command
        defer { if activeCommand === command { activeCommand = nil } }
        return try await command.run(onOutput: onOutput)
    }

    private func beginOperation() {
        cancellationRequested = false
        isCancelling = false
    }

    private func endOperation() {
        activeCommand = nil
        cancellationRequested = false
        isCancelling = false
    }

    private func checkForCancellation() throws {
        try Task.checkCancellation()
        if cancellationRequested {
            throw CancellationError()
        }
    }

    private func appendLog(_ text: String) {
        logText.append(text)
        if logText.count > 24_000 {
            logText = String(logText.suffix(24_000))
        }
    }

    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func decodePackages(formulae: String, casks: String, outdated: String) throws -> [HomebrewPackage] {
        let outdated = try JSONDecoder().decode(OutdatedPackages.self, from: Data(outdated.utf8))
        return (decodeInstalled(formulae, kind: .formula, outdated: outdated.formulae ?? [])
            + decodeInstalled(casks, kind: .cask, outdated: outdated.casks ?? []))
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func decodeInstalled(
        _ output: String,
        kind: HomebrewPackageKind,
        outdated: [OutdatedPackage]
    ) -> [HomebrewPackage] {
        // The outdated list includes the tap ("user/tap/tool"); the installed list does not.
        let outdatedByName = Dictionary(outdated.map { ($0.shortName, $0) }, uniquingKeysWith: { first, _ in first })
        return output.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard let name = parts.first.map(String.init) else { return nil }
            let installedVersion = parts.dropFirst().map(String.init).joined(separator: ", ")
            let update = outdatedByName[name]
            return HomebrewPackage(
                name: name,
                installedVersion: installedVersion.isEmpty ? String(localized: "Version unavailable") : installedVersion,
                latestVersion: update?.currentVersion,
                kind: kind,
                fullName: update?.name ?? name,
                isPinned: update?.pinned ?? false
            )
        }
    }

    private static func findBrew() -> URL? {
        let commonPaths = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
        let pathEntries = ProcessInfo.processInfo.environment["PATH", default: ""]
            .split(separator: ":")
            .map { "\($0)/brew" }
        return (commonPaths + pathEntries).first { FileManager.default.isExecutableFile(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }

    private struct OutdatedPackages: Decodable {
        let formulae: [OutdatedPackage]?
        let casks: [OutdatedPackage]?
    }

    private struct OutdatedPackage: Decodable {
        let name: String
        let currentVersion: String
        let pinned: Bool?

        var shortName: String { name.split(separator: "/").last.map(String.init) ?? name }

        enum CodingKeys: String, CodingKey {
            case name
            case currentVersion = "current_version"
            case pinned
        }
    }

    private enum PackageAction: Equatable {
        case upgrade
        case uninstall

        var command: String { self == .upgrade ? "upgrade" : "uninstall" }
    }
}

/// Runs one command. Output is drained without blocking a thread, and
/// cancellation is safe before, during, and after launch.
final class HomebrewCommand: @unchecked Sendable {
    private let lock = NSLock()
    private let process = Process()
    private let output = Pipe()
    private let errorOutput: Pipe?
    private let lines = AsyncStream<String>.makeStream()
    private var outputData = Data()
    private var errorData = Data()
    private var pendingLine = Data()
    private var hasLaunched = false
    private var isCancelled = false

    init(executable: URL, arguments: [String], environment: [String: String], mergesErrorOutput: Bool) {
        // Warnings on stderr must not end up in output that gets parsed.
        errorOutput = mergesErrorOutput ? nil : Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errorOutput ?? output
    }

    func run(onOutput: @escaping @Sendable (String) async -> Void = { _ in }) async throws -> String {
        try await withTaskCancellationHandler {
            try launch()
            for await line in lines.stream { await onOutput(line) }
            return try result()
        } onCancel: {
            cancel()
        }
    }

    /// Asks the command to stop, then insists if it does not.
    func cancel() {
        let shouldInterrupt = lock.withLock {
            isCancelled = true
            return hasLaunched && process.isRunning
        }
        guard shouldInterrupt else { return }
        process.interrupt()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 4) { [self] in
            if process.isRunning { process.terminate() }
        }
    }

    private func launch() throws {
        try lock.withLock {
            // Process raises an Objective-C exception when signalled before launch.
            guard !isCancelled else { throw CancellationError() }
            for pipe in [output, errorOutput].compactMap({ $0 }) {
                let descriptor = pipe.fileHandleForReading.fileDescriptor
                _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
                pipe.fileHandleForReading.readabilityHandler = { [weak self] _ in self?.drain() }
            }
            // A child can keep the pipe open after brew exits, so finish on exit rather than EOF.
            process.terminationHandler = { [self] _ in finish() }
            do {
                try process.run()
                hasLaunched = true
            } catch {
                stopReading()
                process.terminationHandler = nil
                throw HomebrewCommandError.failed(error.localizedDescription)
            }
        }
    }

    private func drain() {
        lock.withLock { readAvailable() }
    }

    private func finish() {
        lock.withLock {
            readAvailable()
            stopReading()
            if !pendingLine.isEmpty { lines.continuation.yield(String(decoding: pendingLine, as: UTF8.self)) }
            pendingLine.removeAll()
        }
        process.terminationHandler = nil
        lines.continuation.finish()
    }

    private func readAvailable() {
        let received = read(output)
        outputData.append(received)
        pendingLine.append(received)
        while let newline = pendingLine.firstIndex(of: 0x0A) {
            lines.continuation.yield(String(decoding: pendingLine[...newline], as: UTF8.self))
            pendingLine = Data(pendingLine[pendingLine.index(after: newline)...])
        }
        if let errorOutput { errorData.append(read(errorOutput)) }
    }

    private func read(_ pipe: Pipe) -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let count = Darwin.read(pipe.fileHandleForReading.fileDescriptor, &buffer, buffer.count)
            if count > 0 {
                data.append(contentsOf: buffer[..<count])
            } else {
                // At EOF the handler would otherwise fire continuously.
                if count == 0 { pipe.fileHandleForReading.readabilityHandler = nil }
                return data
            }
        }
    }

    private func stopReading() {
        output.fileHandleForReading.readabilityHandler = nil
        errorOutput?.fileHandleForReading.readabilityHandler = nil
    }

    private func result() throws -> String {
        try lock.withLock {
            // Reading the status of a running process raises an exception.
            guard !isCancelled, !Task.isCancelled, !process.isRunning else { throw CancellationError() }
            let text = String(decoding: outputData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            guard process.terminationStatus == 0 else {
                let detail = String(decoding: errorData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                throw HomebrewCommandError.failed([detail, text].first { !$0.isEmpty }
                    ?? "brew \((process.arguments ?? []).joined(separator: " "))")
            }
            return text
        }
    }
}

private enum HomebrewCommandError: LocalizedError {
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .failed(let detail):
            "\(String(localized: "Homebrew command failed"))\n\(detail)"
        }
    }
}
