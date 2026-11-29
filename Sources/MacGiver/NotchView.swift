import SwiftUI

enum NotchPalette {
    static let surface = Color(red: 0.065, green: 0.067, blue: 0.085)
    static let accent = Color(red: 0.72, green: 0.73, blue: 1)
    static let battery = Color(red: 0.48, green: 0.88, blue: 0.73)
    static let storage = Color(red: 0.59, green: 0.77, blue: 1)
    static let fadeHeight: CGFloat = 26
}

struct NotchPanelMaterial<S: Shape>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let shape: S
    var hasDarkTop = false

    var body: some View {
        GeometryReader { geometry in
            if reduceTransparency {
                shape.fill(NotchPalette.surface)
            } else {
                let fadeStart = max(0.45, 1 - NotchPalette.fadeHeight / max(1, geometry.size.height))
                ZStack {
                    shape.fill(.regularMaterial)
                        .mask(LinearGradient(
                            stops: [
                                .init(color: .black.opacity(0.30), location: 0),
                                .init(color: .black.opacity(0.52), location: fadeStart),
                                .init(color: .clear, location: 1)
                            ],
                            startPoint: .top, endPoint: .bottom
                        ))
                    shape.fill(LinearGradient(
                        stops: [
                            .init(color: .black.opacity(hasDarkTop ? 0.97 : 0.86), location: 0),
                            .init(color: .black.opacity(0.77), location: fadeStart * 0.44),
                            .init(color: .black.opacity(0.61), location: fadeStart),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom
                    ))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct NotchControlGlass: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Group {
            if reduceTransparency {
                Capsule().fill(.white.opacity(0.12))
            } else if #available(macOS 26, *) {
                Color.clear.glassEffect(.regular.tint(.white.opacity(0.06)), in: Capsule())
            } else {
                Capsule().fill(.thinMaterial)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct NotchLauncher: View {
    @EnvironmentObject private var battery: BatteryMonitor
    let layout: NotchLayout
    let controls: NotchSystemControls
    let playback: NotchPlayback
    let onToggle: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let fullWing = (layout.previewWidth - layout.notchWidth) / 2
            let wing = min(fullWing, max(0, (geometry.size.width - layout.notchWidth) / 2))
            let progress = wing / fullWing

            let stripHeight = layout.notchHeight + NotchLayout.launcherLip
            let visiblePlayback = min(NotchLayout.playbackHeight, max(0, geometry.size.height - stripHeight))
            let showPlayback = !controls.isDashboardOpen && visiblePlayback > 0

            VStack(spacing: 0) {
                controlsStrip(wing: wing, fullWing: fullWing)
                    .frame(height: stripHeight)

                if showPlayback {
                    NotchPlaybackStrip(playback: playback, onOpenDashboard: onToggle)
                        .frame(height: NotchLayout.playbackHeight)
                        .frame(height: visiblePlayback, alignment: .top)
                        .clipped()
                        .opacity(min(1, visiblePlayback / 60))
                        .allowsHitTesting(visiblePlayback >= 72)
                        .accessibilityHidden(visiblePlayback < 72)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(.black)
                        .frame(height: layout.notchHeight)
                    if showPlayback {
                        NotchPanelMaterial(shape: UnevenRoundedRectangle(
                            bottomLeadingRadius: 22, bottomTrailingRadius: 22
                        ))
                        .frame(height: visiblePlayback + NotchLayout.launcherLip)
                    }
                }
                .allowsHitTesting(false)
            }
            .task(id: progress >= 0.8) {
                guard progress >= 0.8 else { return }
                while !Task.isCancelled {
                    controls.refresh(displayID: layout.displayID)
                    if !controls.isDashboardOpen { playback.refresh() }
                    do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
                }
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func controlsStrip(wing: CGFloat, fullWing: CGFloat) -> some View {
        HStack(spacing: 0) {
            wingControl(width: wing, fullWidth: fullWing, isLeft: true) {
                levelSlider(
                    "System Volume", symbol: controls.volume == 0 ? "speaker.slash" : "speaker.wave.2",
                    value: controls.volume, tint: NotchPalette.accent, set: controls.setVolume
                )
            }

            Button(action: onToggle) {
                Color.clear
                    .frame(width: layout.notchWidth)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(controls.isDashboardOpen ? Text("Collapse MacGiver") : Text("Open MacGiver"))
            .accessibilityValue(battery.reading.percent == nil ? Text("") : Text("Battery: \(battery.reading.percentText)"))

            wingControl(width: wing, fullWidth: fullWing, isLeft: false) {
                levelSlider("Screen Brightness", symbol: "sun.max", value: controls.brightness, tint: .white) {
                    controls.setBrightness($0, displayID: layout.displayID)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func levelSlider(_ title: LocalizedStringKey, symbol: String, value: Double?, tint: Color,
                             set: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(value == nil ? .secondary : .primary)
                .accessibilityHidden(true)
            Slider(value: Binding(get: { value ?? 0 }, set: set), in: 0...1) {
                Text(title)
            }
            .labelsHidden()
            .controlSize(.small)
            .tint(tint)
            .disabled(value == nil)
            .accessibilityValue(value.map { Text($0, format: .percent.precision(.fractionLength(0))) }
                                ?? Text("Unavailable"))
        }
        .padding(.horizontal, 9)
        .frame(height: 28)
        .background { NotchControlGlass() }
        .padding(.horizontal, 5)
        .help(Text(title))
    }

    private func wingControl<Content: View>(width: CGFloat, fullWidth: CGFloat, isLeft: Bool,
                                            @ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(width: fullWidth)
            .frame(width: width, height: layout.notchHeight, alignment: isLeft ? .trailing : .leading)
            .clipped()
            .opacity(min(1, width / (fullWidth * 0.8)))
            .allowsHitTesting(width >= fullWidth * 0.8)
            .accessibilityHidden(width < fullWidth * 0.8)
            .frame(maxHeight: .infinity, alignment: .top)
    }
}

private struct NotchPlaybackStrip: View {
    let playback: NotchPlayback
    let onOpenDashboard: () -> Void
    @State private var dragPosition: Double?
    @State private var dragIdentity: String?
    @State private var showsSources = false

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 10) {
                artwork
                VStack(alignment: .leading, spacing: 3) {
                    if let details = playback.details {
                        Text(verbatim: details.title)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                    } else {
                        Text("Now Playing")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    HStack(spacing: 4) {
                        sourceMenu
                        if let details = playback.details, !details.subtitle.isEmpty {
                            Text(verbatim: details.subtitle)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let message = playback.message {
                    Image(systemName: "exclamationmark.circle")
                        .foregroundStyle(.orange)
                        .help(message)
                        .accessibilityLabel(Text(verbatim: message))
                }
                HStack(spacing: 2) {
                    transport("Previous Track", symbol: "backward.end.fill", command: .previous)
                    transport("Play or Pause", symbol: playPauseSymbol, command: .playPause)
                    transport("Next Track", symbol: "forward.end.fill", command: .next)
                }
                .padding(3)
                .background { NotchControlGlass() }
                .disabled(playback.isSending)
                NotchIconButton(title: "Open MacGiver", symbol: "square.grid.2x2", action: onOpenDashboard)
                    .background { NotchControlGlass() }
            }
            if showsSources { sourcePicker }
            else { timeline }
        }
        .padding(.horizontal, 15)
        .padding(.top, 7)
        .padding(.bottom, NotchPalette.fadeHeight)
        .onChange(of: playback.details?.identity) {
            dragIdentity = nil
            dragPosition = nil
        }
    }

    private var artwork: some View {
        Group {
            if let data = playback.details?.artworkData, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFill()
            } else if let url = playback.details?.artworkURL {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase { image.resizable().scaledToFill() }
                    else { placeholderArtwork }
                }
            } else {
                placeholderArtwork
            }
        }
        .frame(width: 42, height: 42)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.18))
        }
        .accessibilityHidden(true)
    }

    private var placeholderArtwork: some View {
        Rectangle()
            .fill(LinearGradient(colors: [.white.opacity(0.15), .white.opacity(0.05)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                Image(systemName: "music.note")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
            }
    }

    private var sourceMenu: some View {
        Button {
            showsSources.toggle()
        } label: {
            HStack(spacing: 4) {
                Text(sourceTitle(playback.selected))
                    .font(.caption.weight(.medium))
                Image(systemName: showsSources ? "chevron.up" : "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
            }
            .padding(.horizontal, 4)
            .frame(height: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle(tint: NotchPalette.accent))
        .fixedSize()
        .accessibilityLabel("Media source")
    }

    private var sourcePicker: some View {
        HStack(spacing: 3) {
            ForEach(playback.sources) { source in
                Button {
                    playback.selectSource(source)
                    showsSources = false
                } label: {
                    Text(sourceTitle(source))
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 6)
                        .frame(height: 21)
                        .background(.white.opacity(source == playback.chosenSource ? 0.12 : 0), in: Capsule())
                }
                .buttonStyle(NotchButtonStyle(tint: NotchPalette.accent))
                .accessibilityAddTraits(source == playback.chosenSource ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
    }

    private func sourceTitle(_ source: NotchMediaSource) -> LocalizedStringKey {
        switch source {
        case .automatic: "Automatic"
        case .system: "System Media"
        case .safari: "Safari"
        case .music: "Apple Music"
        case .spotify: "Spotify"
        }
    }

    private var playPauseSymbol: String {
        guard let details = playback.details else { return "playpause.fill" }
        return details.isPlaying ? "pause.fill" : "play.fill"
    }

    @ViewBuilder
    private var timeline: some View {
        if let details = playback.details, let duration = details.duration, duration.isFinite, duration > 0 {
            let position = min(duration, max(0, dragPosition ?? details.elapsed))
            HStack(spacing: 7) {
                time(position)
                Slider(value: Binding(get: { position }, set: { value in
                    if dragIdentity != nil { dragPosition = value }
                    else { playback.seek(value, identity: details.identity) }
                }), in: 0...duration, onEditingChanged: { editing in
                    if editing {
                        dragIdentity = details.identity
                        dragPosition = position
                    } else {
                        if dragIdentity == details.identity, let dragPosition {
                            playback.seek(dragPosition, identity: details.identity)
                        }
                        dragIdentity = nil
                        dragPosition = nil
                    }
                }) {
                    Text("Playback position")
                }
                .controlSize(.mini)
                .labelsHidden()
                .tint(NotchPalette.accent)
                time(duration)
            }
        } else if playback.access == .automation {
            Button("Connect for artwork and progress") { playback.connect() }
                .buttonStyle(.link)
                .font(.caption)
                .disabled(playback.isSending)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if playback.access == .safariJavaScript {
            Text("In Safari, enable Allow JavaScript from Apple Events.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(playback.selected == .system
                 ? "Choose a media source for artwork and progress."
                 : "No playback timeline is available.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func time(_ seconds: Double) -> some View {
        let whole = Int(min(359_999, max(0, seconds.isFinite ? seconds : 0)))
        let value = whole >= 3600
            ? String(format: "%d:%02d:%02d", whole / 3600, whole / 60 % 60, whole % 60)
            : String(format: "%d:%02d", whole / 60, whole % 60)
        return Text(verbatim: value)
            .font(.system(size: 10))
            .monospacedDigit()
            .foregroundStyle(.secondary)
    }

    private func transport(_ title: LocalizedStringKey, symbol: String, command: NotchPlaybackCommand) -> some View {
        Button {
            playback.send(command)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(playback.isSending ? .secondary : .primary)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle(tint: NotchPalette.accent))
        .help(Text(title))
        .accessibilityLabel(Text(title))
    }
}

struct NotchDashboardShape: Shape {
    static let shoulderHeight: CGFloat = 20
    let connectionWidth: CGFloat

    func path(in rect: CGRect) -> Path {
        let shoulder = Self.shoulderHeight
        let left = rect.midX - connectionWidth / 2
        let right = rect.midX + connectionWidth / 2
        let flare = min(12, max(0, (rect.width - connectionWidth) / 2))
        let radius = min(24, rect.width / 2, max(0, (rect.height - shoulder) / 2))

        return Path { path in
            path.move(to: CGPoint(x: left, y: 0))
            path.addLine(to: CGPoint(x: right, y: 0))
            path.addCurve(to: CGPoint(x: rect.maxX, y: shoulder),
                          control1: CGPoint(x: right + flare, y: shoulder),
                          control2: CGPoint(x: rect.maxX, y: 0))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
            path.addQuadCurve(to: CGPoint(x: rect.maxX - radius, y: rect.maxY),
                              control: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: radius, y: rect.maxY))
            path.addQuadCurve(to: CGPoint(x: 0, y: rect.maxY - radius),
                              control: CGPoint(x: 0, y: rect.maxY))
            path.addLine(to: CGPoint(x: 0, y: shoulder))
            path.addCurve(to: CGPoint(x: left, y: 0),
                          control1: CGPoint(x: 0, y: 0),
                          control2: CGPoint(x: left - flare, y: shoulder))
            path.closeSubpath()
        }
    }
}

struct NotchMetrics: View {
    @EnvironmentObject private var battery: BatteryMonitor
    @EnvironmentObject private var storage: StorageMonitor
    let onBattery: () -> Void
    let onStorage: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            metric("Battery", value: battery.reading.percentText, detail: battery.reading.state.localizedTitle,
                   symbol: "battery.75percent", tint: NotchPalette.battery, action: onBattery)
            Divider().frame(height: 44).accessibilityHidden(true)
            metric("Free space", value: storage.reading.freeText,
                   detail: storage.reading.usedPercent == nil
                       ? String(localized: "Storage unavailable")
                       : String(localized: "\(storage.reading.usedPercentText) used",
                                comment: "Used disk percentage in the compact storage tile."),
                   symbol: "internaldrive.fill", tint: NotchPalette.storage, action: onStorage)
        }
        .padding(4)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
    }

    private func metric(_ title: LocalizedStringKey, value: String, detail: String, symbol: String,
                        tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Image(systemName: symbol)
                        .foregroundStyle(tint)
                        .accessibilityHidden(true)
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                Text(value)
                    .font(.system(size: 23, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle(tint: tint))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: "\(value), \(detail)"))
    }
}

struct NotchToolButton: View {
    let title: LocalizedStringKey
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(NotchPalette.accent)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
            }
            .padding(6)
            .frame(maxWidth: .infinity, minHeight: 47)
            .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle(tint: NotchPalette.accent))
    }
}

private struct NotchButtonStyle: ButtonStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        Surface(configuration: configuration, tint: tint)
    }

    private struct Surface: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .background(tint.opacity(configuration.isPressed ? 0.16 : isHovered ? 0.09 : 0),
                            in: RoundedRectangle(cornerRadius: 10))
                .onHover { isHovered = $0 }
        }
    }
}

struct NotchIconButton: View {
    let title: LocalizedStringKey
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 29, height: 29)
                .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle(tint: NotchPalette.accent))
        .help(Text(title))
        .accessibilityLabel(Text(title))
    }
}
