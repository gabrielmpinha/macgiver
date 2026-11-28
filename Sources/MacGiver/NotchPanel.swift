import AppKit
import SwiftUI

struct NotchLayout: Equatable {
    let displayFrame: CGRect
    let centerX: CGFloat
    let top: CGFloat
    let compactWidth: CGFloat
    let expandedWidth: CGFloat
    let expandedMaxHeight: CGFloat

    static let compactHeight: CGFloat = 27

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

        displayFrame = frame
        centerX = (notchLeft + notchRight) / 2
        top = frame.maxY - topInset
        let horizontalRoom = 2 * min(centerX - visibleFrame.minX, visibleFrame.maxX - centerX) - 24
        guard horizontalRoom >= 360, top - visibleFrame.minY >= 180 else { return nil }

        expandedWidth = min(460, horizontalRoom)
        compactWidth = min(notchRight - notchLeft, expandedWidth)
        expandedMaxHeight = min(690, top - visibleFrame.minY - 12)
    }

    func panelFrame(width: CGFloat, height: CGFloat) -> CGRect {
        CGRect(x: centerX - width / 2, y: top - height, width: width, height: height)
    }
}

@MainActor
final class NotchPanel: NSPanel {
    var makeLauncher: ((CGFloat) -> AnyView)?
    var makeDashboard: ((CGFloat, CGFloat) -> AnyView)?

    private var layout: NotchLayout?
    private var isExpanded = false
    private var presentationID = UUID()
    private var outsideClickMonitor: Any?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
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
        collapse()
        self.layout = layout
        showLauncher(at: layout)
    }

    func expand() {
        guard !isExpanded, let layout, let makeDashboard else { return }
        isExpanded = true
        let id = UUID()
        presentationID = id
        let dashboard = makeDashboard(layout.expandedWidth, layout.expandedMaxHeight)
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
        guard let makeLauncher else { return }
        let hosting = NSHostingView(rootView: makeLauncher(layout.compactWidth))
        hosting.sizingOptions = []
        contentView = hosting
        setFrame(layout.panelFrame(width: layout.compactWidth, height: NotchLayout.compactHeight), display: true)
        orderFront(nil)
    }

    private func resizeDashboard(to height: CGFloat, at layout: NotchLayout) {
        guard height.isFinite, height > 0 else { return }
        let frame = layout.panelFrame(width: layout.expandedWidth, height: min(ceil(height), layout.expandedMaxHeight))
        guard frame != self.frame else { return }
        setFrame(frame, display: true)
    }
}
