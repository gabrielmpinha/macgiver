import AppKit
import QuartzCore
import SwiftUI

struct NotchLayout: Equatable {
    let displayFrame: CGRect
    let displayID: CGDirectDisplayID?
    let centerX: CGFloat
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let previewWidth: CGFloat
    let expandedWidth: CGFloat
    let expandedMaxHeight: CGFloat

    static let launcherLip: CGFloat = 6
    static let playbackHeight: CGFloat = 110

    @MainActor
    static var current: Self? {
        // An external display may be the primary display while the MacBook is open.
        for screen in NSScreen.screens {
            guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else {
                continue
            }
            if let layout = Self(
                frame: screen.frame, visibleFrame: screen.visibleFrame,
                topInset: screen.safeAreaInsets.top, notchLeft: left.maxX, notchRight: right.minX,
                displayID: (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            ) {
                return layout
            }
        }
        return nil
    }

    init?(frame: CGRect, visibleFrame: CGRect, topInset: CGFloat, notchLeft: CGFloat, notchRight: CGFloat,
          displayID: CGDirectDisplayID? = nil) {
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
        self.displayID = displayID
        self.centerX = centerX
        self.notchWidth = notchWidth
        notchHeight = topInset
        let previewWidth = min(notchWidth + 240, horizontalRoom)
        self.previewWidth = previewWidth
        expandedWidth = min(max(460, previewWidth + 40), horizontalRoom)
        expandedMaxHeight = min(690, top - visibleFrame.minY - 12)
    }

    func launcherFrame(preview: Bool) -> CGRect {
        let playbackHeight = preview ? Self.playbackHeight : 0
        return alignedFrame(width: preview ? previewWidth : notchWidth,
                            height: notchHeight + Self.launcherLip + playbackHeight)
    }

    func dashboardFrame(contentHeight: CGFloat) -> CGRect {
        alignedFrame(width: expandedWidth, height: contentHeight + notchHeight)
    }

    private func alignedFrame(width: CGFloat, height: CGFloat) -> CGRect {
        CGRect(x: centerX - width / 2, y: displayFrame.maxY - height, width: width, height: height)
    }

    func hoverRegion(preview: Bool) -> CGRect {
        let frame = launcherFrame(preview: preview)
        // The pointer can jump to the lower edge when it crosses the cutout.
        let bottomTolerance: CGFloat = preview ? 12 : 7
        return CGRect(x: frame.minX, y: frame.minY - bottomTolerance,
                      width: frame.width, height: frame.height + bottomTolerance)
    }
}

@MainActor
final class NotchPanel: NSPanel {
    var makeLauncher: ((NotchLayout) -> AnyView)?
    var makeDashboard: ((NotchLayout) -> AnyView)?
    /// Returns true when Escape went back a page instead of closing.
    var handleEscape: (() -> Bool)?

    private var layout: NotchLayout?
    let controls = NotchSystemControls()
    let playback = NotchPlayback()
    private var isExpanded: Bool { controls.isDashboardOpen }
    private var launcher: NSHostingView<AnyView>?
    private var dashboard: NotchDashboardViewport?
    private var frameTransition: NotchFrameTransition?
    private var transitionCompletion: (() -> Void)?
    private var frameClock: CADisplayLink?
    private var isCenterPress = false
    private var isGlobalCenterPress = false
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
        animationBehavior = .none
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        title = "MacGiver"
    }

    override var canBecomeKey: Bool { isExpanded }
    override var canBecomeMain: Bool { false }

    func present(at layout: NotchLayout) {
        guard self.layout != layout || !isVisible else { return }
        dismiss()
        self.layout = layout
        showLauncher(at: layout)
    }

    func toggleDashboard() {
        if isExpanded { collapse() } else { expand() }
    }

    func expand() {
        guard !isExpanded, let layout, let launcher, let makeDashboard else { return }
        stopMonitoringHover()
        controls.isDashboardOpen = true

        let viewport: NotchDashboardViewport
        if let dashboard {
            viewport = dashboard
        } else {
            let id = UUID()
            presentationID = id
            let view = makeDashboard(layout)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [weak self] height in
                    Task { @MainActor in
                        guard let self, self.presentationID == id else { return }
                        self.resizeDashboard(to: height, at: layout)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            let hosting = NSHostingView(rootView: view)
            let size = hosting.fittingSize
            hosting.sizingOptions = []
            viewport = NotchDashboardViewport(
                content: hosting, launcher: launcher, layout: layout,
                height: size.height > 0 ? min(ceil(size.height), layout.expandedMaxHeight) : layout.expandedMaxHeight
            )
            dashboard = viewport
            stopFrameTransition()
            contentView = viewport
        }

        viewport.isInteractive = true
        viewport.showsPlayback = false
        makeKeyAndOrderFront(nil)
        makeFirstResponder(viewport.dashboardContent)
        animateFrame(to: layout.dashboardFrame(contentHeight: viewport.contentHeight),
                     duration: NotchFrameTransition.dashboardOpeningDuration)

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [
            .leftMouseDown, .rightMouseDown, .otherMouseDown
        ]) { [weak self] _ in
            MainActor.assumeIsolated { self?.collapse() }
        }
    }

    func collapse(animated: Bool = true) {
        guard let dashboard, let layout, isExpanded || !animated else { return }
        controls.isDashboardOpen = false
        stopMonitoringOutsideClicks()
        dashboard.isInteractive = false
        resignKey()
        let staysPreviewing = animated && layout.hoverRegion(preview: true).contains(NSEvent.mouseLocation)
        dashboard.showsPlayback = staysPreviewing
        if staysPreviewing { playback.refresh() }
        let finish: () -> Void = { [weak self] in
            self?.showLauncher(at: layout, preview: staysPreviewing)
            if staysPreviewing { self?.updateHover() }
        }
        if animated {
            animateFrame(to: layout.launcherFrame(preview: staysPreviewing), duration: 0.21, completion: finish)
        } else {
            stopFrameTransition()
            finish()
        }
    }

    func dismiss() {
        controls.isDashboardOpen = false
        isCenterPress = false
        presentationID = UUID()
        stopMonitoringOutsideClicks()
        stopMonitoringHover()
        stopFrameTransition()
        layout = nil
        dashboard = nil
        launcher = nil
        orderOut(nil)
        contentView = nil
    }

    private func stopMonitoringOutsideClicks() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
    }

    override func sendEvent(_ event: NSEvent) {
        if isExpanded, event.type == .keyDown, event.charactersIgnoringModifiers == "\u{1b}",
           event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
            if handleEscape?() != true { collapse() }
            return
        }

        if let layout, event.type == .leftMouseDown || event.type == .leftMouseUp {
            let point = convertPoint(toScreen: event.locationInWindow)
            let center = layout.launcherFrame(preview: false)
            if event.type == .leftMouseDown {
                isCenterPress = center.contains(point)
                if isCenterPress { return }
            } else if event.type == .leftMouseUp, isCenterPress {
                isCenterPress = false
                if event.clickCount < 2, center.contains(point) { toggleDashboard() }
                return
            }
        }
        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) {
        collapse()
    }

    private func showLauncher(at layout: NotchLayout, preview: Bool = false) {
        dashboard = nil
        presentationID = UUID()
        isPreviewing = preview
        if launcher == nil, let makeLauncher {
            let hosting = NSHostingView(rootView: makeLauncher(layout))
            hosting.sizingOptions = []
            launcher = hosting
        }
        level = .statusBar
        setFrame(layout.launcherFrame(preview: preview), display: false)
        launcher?.removeFromSuperview()
        contentView = launcher
        orderFront(nil)
        startMonitoringHover()
    }

    private func updateLauncher(at layout: NotchLayout, preview: Bool) {
        isPreviewing = preview
        if preview { playback.refresh() }
        animateFrame(to: layout.launcherFrame(preview: preview), duration: 0.15)
    }

    private func startMonitoringHover() {
        // AppKit invokes both event monitors on the main thread. The global
        // monitor catches the cutout boundary while another app has focus.
        globalHoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: [
            .mouseMoved, .leftMouseDown, .leftMouseUp
        ]) { [weak self] event in
            MainActor.assumeIsolated { self?.handleGlobalLauncherEvent(event) }
        }
        localHoverMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            MainActor.assumeIsolated { self?.updateHover() }
            return event
        }
    }

    private func handleGlobalLauncherEvent(_ event: NSEvent) {
        if event.type == .mouseMoved {
            updateHover()
            return
        }
        // The window server can deliver a click near the hardware cutout to
        // the app underneath, even when the pointer is inside our preview.
        guard isPreviewing, let layout else {
            isGlobalCenterPress = false
            return
        }
        let center = layout.launcherFrame(preview: false)
        let isInCenter = center.contains(NSEvent.mouseLocation)
        if event.type == .leftMouseDown {
            isGlobalCenterPress = isInCenter
        } else {
            let shouldOpen = isGlobalCenterPress && isInCenter && event.clickCount < 2
            isGlobalCenterPress = false
            if shouldOpen { expand() }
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
                do { try await Task.sleep(for: .milliseconds(65)) } catch { return }
                guard let self else { return }
                self.hoverTask = nil
                guard layout.hoverRegion(preview: false).contains(NSEvent.mouseLocation) else { return }
                self.updateLauncher(at: layout, preview: true)
            }
        }
    }

    private func stopMonitoringHover() {
        isGlobalCenterPress = false
        hoverTask?.cancel()
        hoverTask = nil
        if let globalHoverMonitor { NSEvent.removeMonitor(globalHoverMonitor) }
        if let localHoverMonitor { NSEvent.removeMonitor(localHoverMonitor) }
        globalHoverMonitor = nil
        localHoverMonitor = nil
    }

    private func resizeDashboard(to height: CGFloat, at layout: NotchLayout) {
        guard let dashboard, height.isFinite, height > 0 else { return }
        let measured = min(ceil(height), layout.expandedMaxHeight)
        guard dashboard.contentHeight != measured else { return }
        dashboard.contentHeight = measured
        guard isExpanded else { return }
        animateFrame(to: layout.dashboardFrame(contentHeight: measured), duration: 0.18)
    }

    private func animateFrame(to target: CGRect, duration: TimeInterval, completion: (() -> Void)? = nil) {
        guard frame != target, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            stopFrameTransition()
            setFrame(target, display: false)
            completion?()
            return
        }

        // Retarget from the last on-screen frame when the pointer reverses direction.
        frameTransition = NotchFrameTransition(from: frame, to: target, duration: duration)
        transitionCompletion = completion
        if frameClock == nil {
            let clock = displayLink(target: self, selector: #selector(advanceFrame(_:)))
            frameClock = clock
            clock.add(to: .main, forMode: .common)
        }
    }

    @objc private func advanceFrame(_ clock: CADisplayLink) {
        guard var transition = frameTransition else { return }
        if transition.startedAt == nil {
            transition.startedAt = clock.targetTimestamp
            frameTransition = transition
        }
        let elapsed = clock.targetTimestamp - (transition.startedAt ?? clock.targetTimestamp)
        if elapsed >= transition.duration {
            let completion = transitionCompletion
            stopFrameTransition()
            setFrame(transition.to, display: false)
            completion?()
        } else {
            setFrame(transition.frame(at: elapsed), display: false)
        }
    }

    private func stopFrameTransition() {
        frameClock?.invalidate()
        frameClock = nil
        frameTransition = nil
        transitionCompletion = nil
    }
}

struct NotchFrameTransition {
    static let dashboardOpeningDuration: TimeInterval = 0.26

    let from: CGRect
    let to: CGRect
    let duration: TimeInterval
    var startedAt: CFTimeInterval?

    func frame(at elapsed: TimeInterval) -> CGRect {
        let time = min(1, max(0, elapsed / duration))
        let progress = time * time * (3 - 2 * time)
        return CGRect(
            x: from.minX + (to.minX - from.minX) * progress,
            y: from.minY + (to.minY - from.minY) * progress,
            width: from.width + (to.width - from.width) * progress,
            height: from.height + (to.height - from.height) * progress
        )
    }
}

/// The window reveals a full-size dashboard so controls and charts don't resize
/// on every animation frame.
@MainActor
private final class NotchDashboardViewport: NSView {
    let dashboardContent: NSView
    private let launcher: NSView
    private let notchLayout: NotchLayout
    var contentHeight: CGFloat { didSet { needsLayout = true } }
    var isInteractive = true
    var showsPlayback = false { didSet { needsLayout = true } }

    init(content: NSView, launcher: NSView, layout: NotchLayout, height: CGFloat) {
        dashboardContent = content
        self.launcher = launcher
        notchLayout = layout
        contentHeight = height
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        addSubview(content)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil, launcher.superview !== self {
            addSubview(launcher)
        }
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        dashboardContent.frame = CGRect(
            x: (bounds.width - notchLayout.expandedWidth) / 2, y: notchLayout.notchHeight,
            width: notchLayout.expandedWidth, height: contentHeight
        )
        let stripWidth = min(bounds.width, notchLayout.previewWidth)
        let stripHeight = notchLayout.notchHeight + NotchLayout.launcherLip
        let playbackHeight = NotchLayout.playbackHeight
        let remaining = max(0, bounds.height - stripHeight - playbackHeight)
        let playbackReveal = showsPlayback ? max(0, playbackHeight - remaining) : 0
        launcher.frame = CGRect(
            x: (bounds.width - stripWidth) / 2, y: 0,
            width: stripWidth,
            height: stripHeight + playbackReveal
        )
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return isInteractive || hit?.isDescendant(of: launcher) == true ? hit : nil
    }
}
