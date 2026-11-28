import AppKit
import SwiftUI

struct NotchLayout: Equatable {
    let displayFrame: CGRect
    let centerX: CGFloat
    let top: CGFloat
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let previewWidth: CGFloat
    let expandedWidth: CGFloat
    let expandedMaxHeight: CGFloat

    static let launcherLip: CGFloat = 6

    @MainActor
    static var current: Self? {
        // An external display may be the primary display while the MacBook is open.
        for screen in NSScreen.screens {
            guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else {
                continue
            }
            if let layout = Self(
                frame: screen.frame, visibleFrame: screen.visibleFrame,
                topInset: screen.safeAreaInsets.top, notchLeft: left.maxX, notchRight: right.minX
            ) {
                return layout
            }
        }
        return nil
    }

    init?(frame: CGRect, visibleFrame: CGRect, topInset: CGFloat, notchLeft: CGFloat, notchRight: CGFloat) {
        guard topInset > 0, notchLeft > frame.minX, notchRight < frame.maxX, notchRight > notchLeft else {
            return nil
        }

        let centerX = (notchLeft + notchRight) / 2
        let top = frame.maxY - topInset
        let notchWidth = notchRight - notchLeft
        let horizontalRoom = 2 * min(centerX - visibleFrame.minX, visibleFrame.maxX - centerX) - 24
        guard horizontalRoom >= max(360, notchWidth + 96),
              top - visibleFrame.minY >= 180 else { return nil }

        displayFrame = frame
        self.centerX = centerX
        self.top = top
        self.notchWidth = notchWidth
        notchHeight = topInset
        previewWidth = min(notchWidth + 144, horizontalRoom)
        expandedWidth = min(max(460, notchWidth + 48), horizontalRoom)
        expandedMaxHeight = min(690, top - visibleFrame.minY - 12)
    }

    func launcherFrame(preview: Bool) -> CGRect {
        let width = preview ? previewWidth : notchWidth
        let height = notchHeight + Self.launcherLip
        return CGRect(x: centerX - width / 2, y: displayFrame.maxY - height, width: width, height: height)
    }

    func hoverRegion(preview: Bool) -> CGRect {
        let frame = launcherFrame(preview: preview)
        // The pointer can jump to the lower edge when it crosses the cutout.
        let bottomTolerance: CGFloat = preview ? 12 : 7
        return CGRect(x: frame.minX, y: frame.minY - bottomTolerance,
                      width: frame.width, height: frame.height + bottomTolerance)
    }

    func panelFrame(width: CGFloat, height: CGFloat) -> CGRect {
        CGRect(x: centerX - width / 2, y: top - height, width: width, height: height)
    }
}

@MainActor
final class NotchPanel: NSPanel {
    var makeLauncher: ((NotchLayout, Bool) -> AnyView)?
    var makeDashboard: ((NotchLayout) -> AnyView)?

    private var layout: NotchLayout?
    private var isExpanded = false
    private var presentationID = UUID()
    private var outsideClickMonitor: Any?
    private var globalHoverMonitor: Any?
    private var localHoverMonitor: Any?
    private var hoverTask: Task<Void, Never>?
    private var isPreviewing = false

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        acceptsMouseMovedEvents = true
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        title = "MacGiver"
    }

    override var canBecomeKey: Bool { isExpanded }
    override var canBecomeMain: Bool { false }

    func present(at layout: NotchLayout) {
        guard self.layout != layout || !isVisible else { return }
        stopMonitoringOutsideClicks()
        stopMonitoringHover()
        if isExpanded { orderOut(nil) }
        isExpanded = false
        presentationID = UUID()
        self.layout = layout
        showLauncher(at: layout)
    }

    func expand() {
        guard !isExpanded, let layout, let makeDashboard else { return }
        stopMonitoringHover()
        isExpanded = true
        level = .floating
        hasShadow = true
        let id = UUID()
        presentationID = id
        let dashboard = makeDashboard(layout)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [weak self] height in
                Task { @MainActor in
                    guard let self, self.presentationID == id else { return }
                    self.resizeDashboard(to: height, at: layout)
                }
            }
        let hosting = NSHostingView(rootView: dashboard)
        hosting.sizingOptions = []
        // The initial size is measured before ordering front. Live content
        // changes are measured independently of the panel's current height.
        let height = hosting.fittingSize.height
        contentView = hosting
        resizeDashboard(to: height > 0 ? height : layout.expandedMaxHeight, at: layout)
        makeKeyAndOrderFront(nil)
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [
            .leftMouseDown, .rightMouseDown, .otherMouseDown
        ]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.presentationID == id else { return }
                self.collapse()
            }
        }
    }

    func collapse() {
        guard isExpanded, let layout else { return }
        isExpanded = false
        presentationID = UUID()
        stopMonitoringOutsideClicks()
        orderOut(nil)
        showLauncher(at: layout)
    }

    func dismiss() {
        isExpanded = false
        presentationID = UUID()
        stopMonitoringOutsideClicks()
        stopMonitoringHover()
        layout = nil
        orderOut(nil)
        contentView = nil
    }

    private func stopMonitoringOutsideClicks() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
    }

    override func cancelOperation(_ sender: Any?) {
        collapse()
    }

    private func showLauncher(at layout: NotchLayout) {
        level = .statusBar
        hasShadow = false
        updateLauncher(at: layout, preview: false)
        orderFront(nil)
        startMonitoringHover()
    }

    private func updateLauncher(at layout: NotchLayout, preview: Bool) {
        guard let makeLauncher else { return }
        isPreviewing = preview
        let hosting = NSHostingView(rootView: makeLauncher(layout, preview))
        hosting.sizingOptions = []
        contentView = hosting
        setFrame(layout.launcherFrame(preview: preview), display: true)
    }

    private func startMonitoringHover() {
        // AppKit invokes both event monitors on the main thread. The global
        // monitor catches the cutout boundary while another app has focus.
        globalHoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateHover() }
        }
        localHoverMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            MainActor.assumeIsolated { self?.updateHover() }
            return event
        }
    }

    private func updateHover() {
        guard !isExpanded, let layout else { return }
        let inside = layout.hoverRegion(preview: isPreviewing).contains(NSEvent.mouseLocation)
        if !inside {
            hoverTask?.cancel()
            hoverTask = nil
            if isPreviewing { updateLauncher(at: layout, preview: false) }
        } else if !isPreviewing, hoverTask == nil {
            hoverTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .milliseconds(105)) } catch { return }
                guard let self else { return }
                self.hoverTask = nil
                guard layout.hoverRegion(preview: false).contains(NSEvent.mouseLocation) else { return }
                self.updateLauncher(at: layout, preview: true)
            }
        }
    }

    private func stopMonitoringHover() {
        hoverTask?.cancel()
        hoverTask = nil
        if let globalHoverMonitor { NSEvent.removeMonitor(globalHoverMonitor) }
        if let localHoverMonitor { NSEvent.removeMonitor(localHoverMonitor) }
        globalHoverMonitor = nil
        localHoverMonitor = nil
    }

    private func resizeDashboard(to height: CGFloat, at layout: NotchLayout) {
        guard height.isFinite, height > 0 else { return }
        let frame = layout.panelFrame(width: layout.expandedWidth, height: min(ceil(height), layout.expandedMaxHeight))
        guard frame != self.frame else { return }
        setFrame(frame, display: true)
    }
}
