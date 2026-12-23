import AppKit
import SwiftUI

enum Metrics {
    static let panelWidth: CGFloat = 360
    static let padding: CGFloat = 12
    static let spacing: CGFloat = 8
    static let tileRadius: CGFloat = 12
}

/// The app mark: one paperclip wire bent into an "M".
struct PaperclipM: Shape {
    func path(in rect: CGRect) -> Path {
        // Geometry matches Resources/MacGiver.icon, including room for the stroke.
        let bounds = CGRect(x: 199, y: 217, width: 626, height: 626)
        let scale = min(rect.width / bounds.width, rect.height / bounds.height)
        let transform = CGAffineTransform(translationX: rect.midX, y: rect.midY)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -bounds.midX, y: -bounds.midY)
        var path = Path()
        path.move(to: CGPoint(x: 356, y: 560))
        path.addArc(tangent1End: CGPoint(x: 356, y: 762), tangent2End: CGPoint(x: 294, y: 762), radius: 62)
        path.addArc(tangent1End: CGPoint(x: 232, y: 762), tangent2End: CGPoint(x: 232, y: 700), radius: 62)
        path.addArc(tangent1End: CGPoint(x: 232, y: 156), tangent2End: CGPoint(x: 354, y: 325), radius: 68)
        path.addArc(tangent1End: CGPoint(x: 512, y: 544), tangent2End: CGPoint(x: 670, y: 325), radius: 34)
        path.addArc(tangent1End: CGPoint(x: 792, y: 156), tangent2End: CGPoint(x: 792, y: 366), radius: 68)
        path.addArc(tangent1End: CGPoint(x: 792, y: 762), tangent2End: CGPoint(x: 730, y: 762), radius: 62)
        path.addArc(tangent1End: CGPoint(x: 668, y: 762), tangent2End: CGPoint(x: 668, y: 700), radius: 62)
        path.addLine(to: CGPoint(x: 668, y: 560))
        return path.applying(transform)
    }

    static func lineWidth(for size: CGFloat) -> CGFloat { size * 66 / 626 }

    @MainActor
    static let menuBarImage: NSImage = {
        let size: CGFloat = 17
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(PaperclipM().path(in: rect).cgPath)
            context.setLineWidth(lineWidth(for: size))
            context.setLineCap(.round)
            context.strokePath()
            return true
        }
        image.isTemplate = true
        return image
    }()
}

/// Shared surface for tiles, rows, and groups.
struct TileBackground: View {
    @Environment(\.colorSchemeContrast) private var contrast
    var isHighlighted = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.tileRadius, style: .continuous)
        shape
            .fill(.primary.opacity(isHighlighted ? 0.11 : 0.06))
            .overlay {
                if contrast == .increased { shape.strokeBorder(.primary.opacity(0.5)) }
            }
    }
}

struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Surface(configuration: configuration)
    }

    private struct Surface: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled
        let configuration: ButtonStyleConfiguration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .background { TileBackground(isHighlighted: isEnabled && (isHovered || configuration.isPressed)) }
                .contentShape(RoundedRectangle(cornerRadius: Metrics.tileRadius, style: .continuous))
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
                .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: isHovered)
                .onHover { isHovered = $0 }
        }
    }
}

/// Rows inside a group highlight without drawing their own card.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Surface(configuration: configuration)
    }

    private struct Surface: View {
        let configuration: ButtonStyleConfiguration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .contentShape(Rectangle())
                .background(.primary.opacity(configuration.isPressed ? 0.1 : isHovered ? 0.05 : 0))
                .onHover { isHovered = $0 }
        }
    }
}

struct IconButton: View {
    let title: LocalizedStringKey
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(TileButtonStyle())
        .help(Text(title))
    }
}

struct ControlTile: View {
    let title: LocalizedStringKey
    let state: String
    let symbol: String
    var isOn = false

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(width: 32, height: 32)
                .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.1)), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.callout.weight(.medium))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(state)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
    }
}

/// Looks like a tile and stays a switch for VoiceOver and Voice Control.
struct ControlTileToggleStyle: ToggleStyle {
    let title: LocalizedStringKey
    let state: String
    let symbol: String

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            ControlTile(title: title, state: state, symbol: symbol, isOn: configuration.isOn)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .accessibilityValue(state)
        }
    }
}

struct PanelSection<Content: View>: View {
    var title: LocalizedStringKey?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { TileBackground() }
                .clipShape(RoundedRectangle(cornerRadius: Metrics.tileRadius, style: .continuous))
        }
    }
}

struct RowDivider: View {
    var inset: CGFloat = 12

    var body: some View {
        Divider().padding(.leading, inset)
    }
}

struct ValueRow: View {
    let title: LocalizedStringKey
    let value: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 1) {
                Text(value).monospacedDigit()
                if let detail { Text(detail).font(.caption) }
            }
            .foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

struct PanelPage<Trailing: View, Content: View>: View {
    let title: LocalizedStringKey
    let onBack: () -> Void
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.padding) {
            HStack {
                IconButton(title: "Back", symbol: "chevron.left", action: onBack)
                    .keyboardShortcut("[", modifiers: .command)
                Spacer()
                trailing
            }
            .overlay {
                Text(title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
    }
}

/// Explains a problem next to the control that has it, with a way to fix it.
struct Notice<Actions: View>: View {
    let message: String
    var symbol = "exclamationmark.triangle.fill"
    var tint: Color = .orange
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 7) {
                Text(message)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                HStack { actions }
                    .controlSize(.small)
            }
            Spacer(minLength: 0)
        }
        .font(.callout)
        .padding(10)
        .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: Metrics.tileRadius, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

extension Notice where Actions == EmptyView {
    init(message: String, symbol: String = "exclamationmark.triangle.fill", tint: Color = .orange) {
        self.init(message: message, symbol: symbol, tint: tint) { EmptyView() }
    }
}

struct CapacityBar: View {
    let percent: Double
    var tint: Color = .accentColor

    var body: some View {
        GeometryReader { geometry in
            Capsule().fill(.primary.opacity(0.12))
                .overlay(alignment: .leading) {
                    Capsule().fill(tint)
                        .frame(width: geometry.size.width * min(1, max(0, percent / 100)))
                }
                .clipShape(Capsule())
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// Fits its content and scrolls only past the height available on screen.
struct PanelScrollView<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        PanelHeightLimit(maxHeight: maxHeight) {
            ScrollView {
                content.frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// Reports the content's natural height before the hosting window is visible.
private struct PanelHeightLimit: Layout {
    let maxHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let ideal = content.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: ideal.width, height: min(ideal.height, maxHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
