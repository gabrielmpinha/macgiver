import SwiftUI

struct GitHubUpdatesPanel: View {
    @ObservedObject var checker: GitHubReleaseChecker
    let onBack: () -> Void

    var body: some View {
        PanelPage(title: "Updates", onBack: onBack) {
            if checker.isChecking {
                ProgressView().controlSize(.small).frame(width: 28, height: 28)
            } else {
                IconButton(title: "Check for updates", symbol: "arrow.clockwise") { Task { await checker.check() } }
                    .keyboardShortcut("r", modifiers: .command)
            }
        } content: {
            if let message = checker.errorMessage {
                Notice(message: message) {
                    Button("Try again") { Task { await checker.check() } }
                }
            }
            if let release = checker.latestRelease {
                status(release)
                notes(release)
            } else if checker.errorMessage == nil {
                ProgressView("Checking GitHub Releases…").frame(maxWidth: .infinity, minHeight: 140)
            }
        }
        .task { await checker.checkIfNeeded() }
    }

    private func status(_ release: GitHubRelease) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: checker.updateAvailable ? "arrow.down.circle.fill" : "checkmark.circle.fill")
                    .font(.title)
                    .foregroundStyle(checker.updateAvailable ? Color.accentColor : .green)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Group {
                        if checker.updateAvailable { Text("Version \(release.version) is available") } else { Text("You’re up to date") }
                    }
                    .font(.callout.weight(.medium))
                    Text("Current version: \(AppMetadata.version)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if checker.updateAvailable {
                Text("Download the DMG, open it, then drag MacGiver to Applications.")
                    .font(.caption).foregroundStyle(.secondary)
                Button(action: checker.downloadLatestRelease) { Text("Download update").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
        }
        .padding(12)
        .background { TileBackground() }
    }

    private func notes(_ release: GitHubRelease) -> some View {
        PanelSection(title: "Release notes") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(release.name ?? release.tagName).font(.callout.weight(.semibold))
                    Spacer()
                    Text(release.publishedAt, style: .date).font(.caption).foregroundStyle(.secondary)
                }
                ReleaseNotes(markdown: release.body ?? "")
                Button("View on GitHub", action: checker.openReleasePage).buttonStyle(.link).font(.callout)
            }
            .padding(12)
        }
    }
}

/// `Text` renders only inline Markdown, so lay out headings and lists line by line.
struct ReleaseNotes: View {
    enum Block: Equatable {
        case heading(String)
        case bullet(String)
        case paragraph(String)
    }

    let markdown: String

    static func blocks(_ markdown: String) -> [Block] {
        markdown.split(whereSeparator: \.isNewline).compactMap { line in
            let text = line.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { return nil }
            if text.hasPrefix("#") {
                return .heading(text.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces))
            }
            if text.hasPrefix("- ") || text.hasPrefix("* ") { return .bullet(String(text.dropFirst(2))) }
            return .paragraph(text)
        }
    }

    var body: some View {
        let blocks = Self.blocks(markdown)
        VStack(alignment: .leading, spacing: 6) {
            if blocks.isEmpty { Text("No release notes were provided.").foregroundStyle(.secondary) }
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let text): inline(text).fontWeight(.semibold).padding(.top, 4)
                case .bullet(let text):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(verbatim: "•").foregroundStyle(.secondary).accessibilityHidden(true)
                        inline(text)
                    }
                case .paragraph(let text): inline(text)
                }
            }
        }
        .font(.callout)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func inline(_ text: String) -> some View {
        Text((try? AttributedString(markdown: text)) ?? AttributedString(text))
            .fixedSize(horizontal: false, vertical: true)
    }
}
