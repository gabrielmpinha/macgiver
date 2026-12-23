import SwiftUI

struct HomebrewMenuPanel: View {
    @EnvironmentObject private var manager: HomebrewManager
    @ObservedObject var router: PanelRouter
    let onBack: () -> Void

    @State private var showsUpdatesOnly = false
    @State private var showsLog = false
    @State private var hasRequestedPackages = false
    @State private var packageToUninstall: HomebrewPackage?
    @State private var packagesToUpdate: [HomebrewPackage] = []
    @State private var selection: Set<String> = []
    @FocusState private var isSearchFocused: Bool

    private var outdated: [HomebrewPackage] { manager.packages.filter(\.isOutdated) }
    private var selected: [HomebrewPackage] { outdated.filter { selection.contains($0.id) } }
    private var visible: [HomebrewPackage] {
        manager.packages.filter { package in
            (!showsUpdatesOnly || package.isOutdated)
                && (router.search.isEmpty || package.name.localizedCaseInsensitiveContains(router.search))
        }
    }

    var body: some View {
        PanelPage(title: "Homebrew", onBack: onBack) { refreshControl } content: {
            if manager.isAvailable {
                filters
                feedback
                if manager.isBatchRunning || !manager.logText.isEmpty { operationLog }
                if !outdated.isEmpty { updateBar }
                packageList
            } else {
                ContentUnavailableView("Homebrew not found", systemImage: "shippingbox",
                                       description: Text("Install Homebrew, then reopen this panel to manage packages."))
                    .frame(minHeight: 180)
            }
        }
        .task {
            hasRequestedPackages = true
            await manager.refresh()
        }
        .onChange(of: manager.isModifyingPackages) { _, isRunning in
            if isRunning { showsLog = true } else if manager.errorMessage == nil { showsLog = false }
        }
        .confirmationDialog(
            "Uninstall \(packageToUninstall?.name ?? "")?",
            isPresented: Binding(get: { packageToUninstall != nil }, set: { if !$0 { packageToUninstall = nil } }),
            presenting: packageToUninstall
        ) { package in
            Button("Uninstall", role: .destructive) { Task { await manager.uninstall(package) } }
        } message: { _ in
            Text("Homebrew will remove this package. Apps and settings outside Homebrew may remain.")
        }
        .confirmationDialog(
            "Update \(packagesToUpdate.count) packages?",
            isPresented: Binding(get: { !packagesToUpdate.isEmpty }, set: { if !$0 { packagesToUpdate = [] } }),
            presenting: packagesToUpdate
        ) { packages in
            Button("Update") { Task { await manager.upgrade(packages) } }
        } message: { packages in
            Text("Homebrew will update these packages:\n\(packages.map(\.name).joined(separator: "\n"))\n\nThis may take a few minutes.")
        }
    }

    @ViewBuilder
    private var refreshControl: some View {
        if manager.isCancelling {
            ProgressView().controlSize(.small).frame(width: 28, height: 28)
        } else if manager.isOperationRunning {
            IconButton(title: "Cancel Homebrew operation", symbol: "xmark", action: manager.cancelCurrentOperation)
        } else {
            IconButton(title: "Download the latest package index", symbol: "arrow.clockwise") {
                Task { await manager.refresh(updatingIndex: true) }
            }
            .keyboardShortcut("r", modifiers: .command)
        }
    }

    private var filters: some View {
        HStack(spacing: Metrics.spacing) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Search packages", text: $router.search)
                    .textFieldStyle(.plain)
                    .focused($isSearchFocused)
                if !router.search.isEmpty {
                    Button { router.search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background { TileBackground() }
            .background {
                Button("Search packages") { isSearchFocused = true }
                    .keyboardShortcut("f", modifiers: .command)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
            Picker("Package filter", selection: $showsUpdatesOnly) {
                Text("All").tag(false)
                Text("Updates").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
    }

    private var updateBar: some View {
        HStack {
            Button {
                packagesToUpdate = selected.isEmpty ? outdated : selected
            } label: {
                Text(selected.isEmpty ? "Update all (\(outdated.count.formatted()))" : "Update selected (\(selected.count.formatted()))")
            }
            .buttonStyle(.borderedProminent)
            Spacer()
            if selected.isEmpty {
                Button("Select visible updates") { selection.formUnion(visible.filter(\.isOutdated).map(\.id)) }
            } else {
                Button("Clear selection") { selection.removeAll() }
            }
        }
        .buttonStyle(.bordered)
        .disabled(manager.isOperationRunning)
    }

    @ViewBuilder
    private var feedback: some View {
        if let message = manager.errorMessage {
            Notice(message: message)
        } else if let message = manager.statusMessage {
            Text(message).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
        }
        // Separate from the log, so clearing it does not hide the way forward.
        if !manager.terminalRetryPackages.isEmpty {
            Notice(message: String(localized: "Some installers may need administrator interaction."), symbol: "terminal.fill") {
                Menu("Retry in Terminal") {
                    ForEach(manager.terminalRetryPackages) { package in
                        Button(package.name) { manager.retryUpdateInTerminal(package) }
                    }
                }
                .fixedSize()
            }
        }
    }

    private var operationLog: some View {
        PanelSection {
            DisclosureGroup(isExpanded: $showsLog) {
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(manager.logText.isEmpty ? String(localized: "Waiting for Homebrew output…") : manager.logText)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id("log")
                    }
                    .frame(height: 120)
                    .onChange(of: manager.logText) { proxy.scrollTo("log", anchor: .bottom) }
                }
                if !manager.isOperationRunning {
                    Button("Clear log", action: manager.clearLog).buttonStyle(.link).font(.caption)
                }
            } label: {
                HStack {
                    Text(manager.batchProgressMessage ?? String(localized: "Log")).lineLimit(1)
                    Spacer()
                    if manager.isModifyingPackages { ProgressView().controlSize(.small) }
                }
                .font(.callout)
            }
            .padding(10)
        }
    }

    @ViewBuilder
    private var packageList: some View {
        if !manager.isLoaded {
            if manager.isRefreshing || !hasRequestedPackages {
                ProgressView("Loading installed packages…").frame(maxWidth: .infinity, minHeight: 140)
            } else {
                Button("Load packages") { Task { await manager.refresh() } }
                    .frame(maxWidth: .infinity, minHeight: 140)
            }
        } else if visible.isEmpty {
            ContentUnavailableView(emptyTitle, systemImage: showsUpdatesOnly ? "checkmark.circle" : "shippingbox")
                .frame(minHeight: 140)
        } else {
            PanelSection(title: "\(manager.packages.count.formatted()) installed · \(outdated.count.formatted()) updates") {
                LazyVStack(spacing: 0) {
                    ForEach(visible) { package in
                        if package.id != visible.first?.id { RowDivider() }
                        row(package)
                    }
                }
            }
        }
    }

    private func row(_ package: HomebrewPackage) -> some View {
        HStack(spacing: 9) {
            if package.isOutdated {
                Toggle("Select package \(package.name)", isOn: Binding(
                    get: { selection.contains(package.id) },
                    set: { if $0 { selection.insert(package.id) } else { selection.remove(package.id) } }
                ))
                .toggleStyle(.checkbox)
                .labelsHidden()
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(package.name).font(.callout).lineLimit(1)
                    if package.isPinned {
                        Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary)
                            .help("Pinned in Homebrew, so it is not updated.")
                            .accessibilityLabel("Pinned")
                    }
                }
                Text(versionText(package)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if manager.runningPackageID == package.id {
                ProgressView().controlSize(.small)
            } else {
                if package.isOutdated {
                    Button("Update") { Task { await manager.upgrade(package) } }
                        .controlSize(.small)
                        .help("Update \(package.name)")
                        .accessibilityLabel("Update \(package.name)")
                }
                Menu {
                    Button("Uninstall…", role: .destructive) { packageToUninstall = package }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("More actions for \(package.name)")
            }
        }
        .disabled(manager.isOperationRunning)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .contextMenu {
            Button("Uninstall…", role: .destructive) { packageToUninstall = package }
                .disabled(manager.isOperationRunning)
        }
    }

    private func versionText(_ package: HomebrewPackage) -> String {
        let version = package.latestVersion.map { "\(package.installedVersion) → \($0)" } ?? package.installedVersion
        return "\(package.kind.title) · \(version)"
    }

    private var emptyTitle: LocalizedStringKey {
        if showsUpdatesOnly && outdated.isEmpty { return "Everything is up to date" }
        return router.search.isEmpty ? "No packages found" : "No matching packages"
    }
}
