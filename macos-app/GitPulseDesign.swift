import AppKit
import SwiftUI

// Design tokens and shared components. The look comes from the app's own mark: a cobalt
// branch that forks, rejoins and ends in mint. Pages use these pieces instead of their
// own colours, spacing and timing.

/// Every text colour reaches 4.5:1 on every ordinary background of its appearance,
/// pressed rows included.
enum AppPalette {
    static let blue = dynamic(light: 0x3348B8, dark: 0x9CBFFF)
    static let mint = dynamic(light: 0x0B6847, dark: 0x5DDEAD)    // Added/New
    static let amber = dynamic(light: 0x8C4A00, dark: 0xFFC070)   // Modified
    static let red = dynamic(light: 0xB12B40, dark: 0xFF98A6)     // Deleted/Conflicted
    static let purple = dynamic(light: 0x7034A6, dark: 0xD4ABFF)  // Untracked
    static let teal = dynamic(light: 0x006476, dark: 0x66D6E4)    // Renamed

    /// Filled controls and badges. Text on either fill is `onFill`, never plain white.
    static let accentFill = dynamic(light: 0x2451C6, dark: 0x9CBFFF)
    static let accentHover = dynamic(light: 0x1C43B5, dark: 0xB4CFFF)
    static let accentDown = dynamic(light: 0x163795, dark: 0x89AFFC)
    static let dangerFill = dynamic(light: 0xB12B40, dark: 0xFF98A6)
    static let onFill = dynamic(light: 0xFFFFFF, dark: 0x162640)
    /// Switches keep a white knob, so their track stays saturated in both appearances.
    static let switchOn = dynamic(light: 0x2451C6, dark: 0x4B7DF0)

    /// Source list, then the page, then inputs and inspected content.
    static let ground = dynamic(light: 0xEDF2FB, dark: 0x0C1423)
    static let canvas = dynamic(light: 0xF7F9FD, dark: 0x111928)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x151F31)
    static let raised = dynamic(light: 0xFFFFFF, dark: 0x1A2539)

    static let subtleFill = dynamic(light: 0xE9EFF8, dark: 0x202D44)
    static let selected = dynamic(light: 0xE4ECFF, dark: 0x20365B)
    static let pressed = dynamic(light: 0xDCE7FB, dark: 0x253A5B)
    /// Rows of the source list, which sits on the darker `ground`.
    static let navSelected = dynamic(light: 0xD5E1FC, dark: 0x20365B)
    static let navHover = dynamic(light: 0xE1E9F7, dark: 0x18243A)
    static let warningWash = dynamic(light: 0xFFF2DC, dark: 0x382A1A)
    static let errorWash = dynamic(light: 0xFFE9ED, dark: 0x40222D)
    static let successWash = dynamic(light: 0xDFF5EB, dark: 0x16352F)

    static let ink = dynamic(light: 0x162640, dark: 0xF2F6FF)
    static let inkMuted = dynamic(light: 0x52617A, dark: 0xB2C2DA)
    static let inkFaint = inkMuted

    /// `stroke` carries meaning and reaches 3:1. `hairline` only separates.
    static let stroke = dynamic(light: 0x6E7C94, dark: 0x8194B0)
    static let hairline = dynamic(light: 0xDDE4F0, dark: 0x2A364A)
    static let controlEdge = dynamic(light: 0xCBD5E6, dark: 0x3A4A65)

    static let chartGood = blue
    static let chartBad = red

    /// The cobalt surfaces: the overview band and half of the sign-in card.
    static let bandStart = dynamic(light: 0x142956, dark: 0x13294B)
    static let bandEnd = dynamic(light: 0x234FA4, dark: 0x204186)
    static let bandInk = hex(0xFFFFFF)
    static let bandMuted = hex(0xDFECFF)
    static let bandLine = hex(0x83F6CC)
    static let bandWarning = hex(0xFFD28A)
    static let bandError = hex(0xFFB7BD)
    static var band: LinearGradient {
        LinearGradient(colors: [bandStart, bandEnd], startPoint: .leading, endPoint: .trailing)
    }

    static let scrim = dynamic(light: 0x081225, dark: 0x081225)

    static func hex(_ value: UInt32) -> Color {
        Color(.sRGB, red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
              blue: Double(value & 0xFF) / 255)
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

enum GPType {
    static let overview = Font.system(size: 28, weight: .semibold)
    static let metric = Font.system(size: 24, weight: .semibold)
    static let title = Font.system(size: 20, weight: .semibold)
    static let inspector = Font.system(size: 17, weight: .semibold)
    static let section = Font.system(size: 15, weight: .semibold)
    static let row = Font.system(size: 14, weight: .medium)
    static let body = Font.system(size: 13)
    static let control = Font.system(size: 13, weight: .medium)
    static let meta = Font.system(size: 12)
    static let mono = Font.system(size: 12, design: .monospaced)
}

enum Space {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    /// Page margin and the gap between groups.
    static let page: CGFloat = 20
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}

enum Radius {
    static let key: CGFloat = 5
    static let control: CGFloat = 7
    static let selection: CGFloat = 9
    static let card: CGFloat = 12
    static let band: CGFloat = 16
    static let login: CGFloat = 20
}

/// Every movement is one shot and ends by itself. Nothing loops, and a refresh of the
/// data never starts one.
enum Motion {
    static let hover = Animation.easeOut(duration: 0.09)
    static let release = Animation.easeOut(duration: 0.08)
    static let fade = Animation.easeOut(duration: 0.15)
    static let page = Animation.easeOut(duration: 0.22)
    static let enter = Animation.spring(response: 0.36, dampingFraction: 0.9)
    static let sidebar = Animation.spring(response: 0.24, dampingFraction: 0.92)
    static let marker = Animation.spring(response: 0.30, dampingFraction: 0.84)
    static let draw = Animation.easeInOut(duration: 0.7)
    static let toastIn = Animation.easeOut(duration: 0.12)
    static let toastOut = Animation.easeIn(duration: 0.09)
    static let paletteOut = Animation.easeIn(duration: 0.10)
    static let staggerStep = 0.035
}

enum Tone {
    case neutral, info, success, warning, danger

    var color: Color {
        switch self {
        case .neutral: return AppPalette.inkMuted
        case .info: return AppPalette.blue
        case .success: return AppPalette.mint
        case .warning: return AppPalette.amber
        case .danger: return AppPalette.red
        }
    }

    var wash: Color {
        switch self {
        case .neutral: return AppPalette.subtleFill
        case .info: return AppPalette.selected
        case .success: return AppPalette.successWash
        case .warning: return AppPalette.warningWash
        case .danger: return AppPalette.errorWash
        }
    }

    /// The same status on the cobalt band.
    var bandColor: Color {
        switch self {
        case .neutral, .info: return AppPalette.bandMuted
        case .success: return AppPalette.bandLine
        case .warning: return AppPalette.bandWarning
        case .danger: return AppPalette.bandError
        }
    }

    var symbol: String {
        switch self {
        case .neutral: return "minus.circle"
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .danger: return "xmark.octagon.fill"
        }
    }
}

// MARK: - Layout

/// Puts its two children on one line when both fit, otherwise the second goes below.
/// The children stay the same views, so a search field keeps its focus while resizing.
struct FitLine: Layout {
    var spacing: CGFloat = Space.m
    var lineSpacing: CGFloat = Space.s
    /// Smallest useful width of the first child; it wraps down to this before the line breaks.
    var minLeading: CGFloat = 0

    private func arrange(_ width: CGFloat?, _ subviews: Subviews) -> (size: CGSize, places: [(CGPoint, CGSize)]) {
        guard subviews.count == 2 else {
            let size = subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: nil)) ?? .zero
            return (size, [(.zero, size)])
        }
        let trailing = subviews[1].sizeThatFits(.unspecified)
        let ideal = subviews[0].sizeThatFits(.unspecified).width
        let total = width.map { $0.isFinite ? $0 : ideal + spacing + trailing.width } ?? ideal + spacing + trailing.width
        if trailing.width == 0 {
            let size = subviews[0].sizeThatFits(ProposedViewSize(width: total, height: nil))
            return (CGSize(width: total, height: size.height), [(.zero, size), (.zero, .zero)])
        }
        let room = total - spacing - trailing.width
        if room >= (minLeading > 0 ? min(ideal, minLeading) : ideal) - 0.5 {
            let leading = subviews[0].sizeThatFits(ProposedViewSize(width: room, height: nil))
            let height = max(leading.height, trailing.height)
            return (CGSize(width: total, height: height),
                    [(CGPoint(x: 0, y: (height - leading.height) / 2), leading),
                     (CGPoint(x: total - trailing.width, y: (height - trailing.height) / 2), trailing)])
        }
        let leading = subviews[0].sizeThatFits(ProposedViewSize(width: total, height: nil))
        let below = subviews[1].sizeThatFits(ProposedViewSize(width: total, height: nil))
        return (CGSize(width: total, height: leading.height + lineSpacing + below.height),
                [(.zero, leading), (CGPoint(x: 0, y: leading.height + lineSpacing), below)])
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, place) in zip(subviews, arrange(bounds.width, subviews).places) {
            subview.place(at: CGPoint(x: bounds.minX + place.0.x, y: bounds.minY + place.0.y),
                          proposal: ProposedViewSize(place.1))
        }
    }
}

/// Splits a line by fixed shares, so columns line up from row to row.
struct ShareColumns: Layout {
    let shares: [CGFloat]
    var spacing: CGFloat = Space.m
    /// Columns of unequal height start at the top; cells of a row stay centred.
    var top = false

    private func widths(_ total: CGFloat, _ count: Int) -> [CGFloat] {
        let used = shares.prefix(count).reduce(0, +)
        let room = max(0, total - spacing * CGFloat(max(0, count - 1)))
        return shares.prefix(count).map { room * $0 / max(used, 0.001) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 800, height: 0)).width
        let height = zip(subviews, widths(total, subviews.count)).map {
            $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height
        }.max() ?? 0
        return CGSize(width: total, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (subview, width) in zip(subviews, widths(bounds.width, subviews.count)) {
            subview.place(at: CGPoint(x: x, y: top ? bounds.minY : bounds.midY), anchor: top ? .topLeading : .leading,
                          proposal: ProposedViewSize(width: width, height: nil))
            x += width + spacing
        }
    }
}

/// Detail areas at least this wide use the roomier layout.
let wideDetail: CGFloat = 1120

// MARK: - Surfaces

extension View {
    /// White inset for inputs and inspected content. Lists stay flat on the page.
    func insetSurface(_ radius: CGFloat = Radius.card) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(AppPalette.surface, in: shape).overlay(shape.strokeBorder(AppPalette.hairline).allowsHitTesting(false))
    }

    /// Text field drawn on the page: opaque, with an edge that shows focus.
    func fieldChrome(focused: Bool = false, invalid: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        return textFieldStyle(.plain).font(GPType.body)
            .padding(.horizontal, 10).frame(minHeight: 32)
            .background(AppPalette.surface, in: shape)
            .overlay(shape.strokeBorder(invalid ? AppPalette.red : focused ? AppPalette.blue : AppPalette.controlEdge,
                                        lineWidth: focused || invalid ? 2 : 1).allowsHitTesting(false))
    }
}

/// A native list keeps its keyboard and VoiceOver behaviour, but the selection is drawn by
/// the row: the system highlight is grey and inverts the status colours.
extension View {
    func listSelection(_ selected: Bool) -> some View {
        background(NativeHighlightOff())
            .listRowBackground(
                RoundedRectangle(cornerRadius: Radius.selection, style: .continuous)
                    .fill(selected ? AppPalette.selected : .clear)
                    .padding(.horizontal, 10).padding(.vertical, 1)
            )
    }
}

private struct NativeHighlightOff: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            var view = superview
            while let current = view, !(current is NSTableView) { view = current.superview }
            (view as? NSTableView)?.selectionHighlightStyle = .none
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}
}

struct RowButtonStyle: ButtonStyle {
    var radius: CGFloat = Radius.selection

    func makeBody(configuration: Configuration) -> some View { Surface(configuration: configuration, radius: radius) }

    private struct Surface: View {
        let configuration: Configuration
        let radius: CGFloat
        @State private var hovering = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            configuration.label
                .background(configuration.isPressed ? AppPalette.pressed : hovering ? AppPalette.subtleFill : .clear, in: shape)
                .contentShape(.focusEffect, shape)
                .animation(Motion.hover, value: hovering)
                .animation(configuration.isPressed ? nil : Motion.release, value: configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}

/// One filled button per page; everything else is a quiet control on the surface colour.
struct ActionButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View { Surface(configuration: configuration, prominent: prominent) }

    private struct Surface: View {
        let configuration: Configuration
        let prominent: Bool
        @State private var hovering = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.controlSize) private var size

        private var height: CGFloat { size == .large || size == .extraLarge ? 40 : size == .regular ? 32 : 28 }

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: size == .large ? Radius.selection : Radius.control, style: .continuous)
            let danger = configuration.role == .destructive
            let filled = prominent && enabled
            configuration.label
                .font(.system(size: size == .large ? 14 : size == .regular ? 13 : 12, weight: prominent ? .semibold : .medium))
                .lineLimit(1)
                .foregroundStyle(!enabled ? AppPalette.inkMuted : filled ? AppPalette.onFill : danger ? AppPalette.red : AppPalette.ink)
                .padding(.horizontal, size == .large ? 18 : size == .regular ? 13 : 10)
                .frame(minHeight: height)
                .background(fill(danger), in: shape)
                .overlay(shape.strokeBorder(filled ? .clear : enabled ? AppPalette.controlEdge : AppPalette.hairline))
                .contentShape(shape)
                .contentShape(.focusEffect, shape)
                .animation(Motion.hover, value: hovering)
                .animation(configuration.isPressed ? nil : Motion.release, value: configuration.isPressed)
                .onHover { hovering = $0 && enabled }
        }

        private func fill(_ danger: Bool) -> Color {
            guard enabled else { return AppPalette.subtleFill }
            if prominent {
                if danger { return AppPalette.dangerFill }
                return configuration.isPressed ? AppPalette.accentDown : hovering ? AppPalette.accentHover : AppPalette.accentFill
            }
            return configuration.isPressed ? AppPalette.pressed : hovering ? AppPalette.subtleFill : AppPalette.surface
        }
    }
}

extension ButtonStyle where Self == ActionButtonStyle {
    static var primaryAction: ActionButtonStyle { ActionButtonStyle(prominent: true) }
    static var quiet: ActionButtonStyle { ActionButtonStyle() }
}

/// A 30-point square around one symbol. The label is spoken and shown as a tooltip.
struct IconButton: View {
    let label: String
    let symbol: String
    var busy = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Group {
                if busy { ProgressView().controlSize(.small) } else {
                    Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                }
            }
            .foregroundStyle(hovering ? AppPalette.ink : AppPalette.inkMuted)
            .frame(width: 30, height: 30)
            .background(hovering ? AppPalette.subtleFill : .clear, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Keys of a shortcut, drawn as in a menu.
struct KeyHint: View {
    let keys: String

    var body: some View {
        Text(keys).font(.system(size: 11, weight: .medium)).monospacedDigit()
            .foregroundStyle(AppPalette.inkMuted)
            .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 18)
            .background(AppPalette.subtleFill, in: RoundedRectangle(cornerRadius: Radius.key, style: .continuous))
            .accessibilityHidden(true)
    }
}

// MARK: - The branch

/// The mark drawn as a commit graph: one line forks, runs in parallel and rejoins at a
/// mint endpoint. It draws itself once per session and then stands still.
struct BranchArt: View {
    let size: CGSize
    /// Same key, same drawing: the second time it is already complete.
    var key = ""
    /// Large drawings show the commits along the way.
    var detailed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false

    var body: some View {
        let done = drawn || reduceMotion || Played.has("branch-\(key)")
        let line = StrokeStyle(lineWidth: size.height > 70 ? 2.5 : 2, lineCap: .round, lineJoin: .round)
        ZStack {
            Branch(track: 0).trim(from: 0, to: done ? 1 : 0).stroke(AppPalette.bandLine, style: line)
            Branch(track: 1).trim(from: 0, to: done ? 1 : 0).stroke(AppPalette.bandLine.opacity(0.55), style: line)
            if detailed {
                Branch(track: 2).trim(from: 0, to: done ? 1 : 0).stroke(AppPalette.bandLine.opacity(0.28), style: line)
            }
            ForEach(Array(nodes.enumerated()), id: \.offset) { index, node in
                let last = index == nodes.count - 1
                let width: CGFloat = last ? (size.height > 70 ? 14 : 10) : (size.height > 70 ? 11 : 8)
                Circle().fill(last ? AppPalette.bandLine : AppPalette.bandStart)
                    .overlay(Circle().strokeBorder(AppPalette.bandLine, lineWidth: 2))
                    .frame(width: width, height: width)
                    .scaleEffect(done ? 1 : 0.2)
                    .opacity(done ? 1 : 0)
                    .animation(reduceMotion ? nil : Motion.enter.delay(node.x * 0.6), value: drawn)
                    .position(x: node.x * size.width, y: node.y * size.height)
            }
        }
        .frame(width: size.width, height: size.height)
        .onAppear {
            guard !done else { return }
            withAnimation(Motion.draw) { drawn = true }
            Played.markLater("branch-\(key)")
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private var nodes: [CGPoint] {
        detailed
            ? [CGPoint(x: 0.05, y: 0.70), CGPoint(x: 0.22, y: 0.70), CGPoint(x: 0.43, y: 0.18), CGPoint(x: 0.60, y: 0.18),
               CGPoint(x: 0.52, y: 0.70), CGPoint(x: 0.50, y: 0.94), CGPoint(x: 0.94, y: 0.70)]
            : [CGPoint(x: 0.06, y: 0.70), CGPoint(x: 0.50, y: 0.18), CGPoint(x: 0.44, y: 0.70), CGPoint(x: 0.93, y: 0.70)]
    }

    private struct Branch: Shape {
        let track: Int

        func path(in rect: CGRect) -> Path {
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * rect.width, y: y * rect.height) }
            var path = Path()
            switch track {
            case 0:
                path.move(to: point(0.05, 0.70))
                path.addLine(to: point(0.94, 0.70))
            case 1:
                path.move(to: point(0.20, 0.70))
                path.addCurve(to: point(0.42, 0.18), control1: point(0.32, 0.70), control2: point(0.30, 0.18))
                path.addLine(to: point(0.60, 0.18))
                path.addCurve(to: point(0.84, 0.70), control1: point(0.73, 0.18), control2: point(0.71, 0.70))
            default:
                path.move(to: point(0.30, 0.70))
                path.addCurve(to: point(0.45, 0.94), control1: point(0.37, 0.70), control2: point(0.37, 0.94))
                path.addLine(to: point(0.60, 0.94))
                path.addCurve(to: point(0.76, 0.70), control1: point(0.69, 0.94), control2: point(0.68, 0.70))
            }
            return path
        }
    }
}

/// The cobalt band of the overview: what matters now on the left, connections on the right.
struct ConnectionBand<Controls: View>: View {
    let title: String
    let detail: String
    let wide: Bool
    @ViewBuilder let controls: Controls

    var body: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title).font(GPType.overview).foregroundStyle(AppPalette.bandInk)
                    .lineLimit(2).minimumScaleFactor(0.75).fixedSize(horizontal: false, vertical: true)
                Text(detail).font(GPType.body).monospacedDigit().foregroundStyle(AppPalette.bandMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .layoutPriority(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            BranchArt(size: wide ? CGSize(width: 190, height: 64) : CGSize(width: 104, height: 60), key: "band", detailed: wide)
            controls.frame(width: wide ? 460 : 400)
        }
        .padding(.leading, Space.page).padding(.trailing, Space.m)
        .frame(maxWidth: .infinity, minHeight: 112)
        .background(AppPalette.band, in: RoundedRectangle(cornerRadius: Radius.band, style: .continuous))
    }
}

/// One labelled status on the band. White outline on hover and focus, no wash.
struct BandButton: View {
    let label: String
    let symbol: String
    let state: String
    let tone: Tone
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Label(label, systemImage: symbol).font(GPType.meta).foregroundStyle(AppPalette.bandMuted).lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: tone.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(tone.bandColor)
                        .accessibilityHidden(true)
                    Text(state).font(GPType.control.weight(.semibold)).foregroundStyle(AppPalette.bandInk)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, Space.m).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
        }
        .buttonStyle(BandButtonStyle())
        .help(help)
        .accessibilityElement(children: .combine)
    }
}

private struct BandButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Surface(configuration: configuration) }

    private struct Surface: View {
        let configuration: Configuration
        @State private var hovering = false
        @Environment(\.isFocused) private var focused

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            configuration.label
                .contentShape(shape)
                .overlay(shape.strokeBorder(.white, lineWidth: configuration.isPressed || focused ? 2 : 1)
                    .opacity(hovering || focused || configuration.isPressed ? 1 : 0))
                .focusEffectDisabled()
                .animation(Motion.hover, value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

// MARK: - Page structure

/// Scrolling page body with one readable width and one set of margins.
struct PageBody<Content: View>: View {
    var maxWidth: CGFloat = 1200
    var spacing: CGFloat = Space.page
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) { content }
                .frame(maxWidth: maxWidth, alignment: .leading)
                .padding(Space.page)
                .frame(maxWidth: .infinity)
        }
    }
}

/// Unboxed heading, its explanation below it, then the content. `inset` puts the
/// content on a surface, for things people edit or inspect.
struct SectionGroup<Content: View, Trailing: View>: View {
    let title: String
    var detail: String?
    var inset = false
    @ViewBuilder let content: Content
    @ViewBuilder let trailing: Trailing

    init(_ title: String, detail: String? = nil, inset: Bool = false,
         @ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.detail = detail
        self.inset = inset
        self.content = content()
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .center, spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(title).font(GPType.section).accessibilityAddTraits(.isHeader)
                    if let detail {
                        Text(detail).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: Space.s)
                trailing.controlSize(.small)
            }
            .frame(minHeight: 28)
            if inset {
                VStack(alignment: .leading, spacing: 0) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .insetSurface()
            } else {
                VStack(alignment: .leading, spacing: 0) { content }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

extension SectionGroup where Trailing == EmptyView {
    init(_ title: String, detail: String? = nil, inset: Bool = false, @ViewBuilder content: () -> Content) {
        self.init(title, detail: detail, inset: inset, content: content, trailing: { EmptyView() })
    }
}

/// Filters on the left, search and pickers on the right; two lines when narrow.
struct FilterBar<Filters: View, Tools: View>: View {
    @ViewBuilder let filters: Filters
    @ViewBuilder let tools: Tools

    var body: some View {
        FitLine {
            HStack(spacing: Space.s) { filters }
            HStack(spacing: Space.s) { tools }
        }
        .padding(.horizontal, Space.page)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Subject of the inspector with its status and actions.
struct InspectorHeader<Status: View, Actions: View>: View {
    let title: String
    @ViewBuilder let status: Status
    @ViewBuilder let actions: Actions

    var body: some View {
        FitLine(minLeading: 220) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(GPType.inspector).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: Space.m) { status }
            }
            HStack(spacing: Space.s) { actions }
        }
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(AppPalette.hairline).frame(height: 1).accessibilityHidden(true) }
}

struct RowDivider: View {
    var inset: CGFloat = 40
    var body: some View { Hairline().padding(.leading, inset) }
}

// MARK: - Status and values

/// A status is a symbol plus words, never colour alone. `emphasis` adds the tone's wash.
struct StateLabel: View {
    let text: String
    let tone: Tone
    var symbol: String?
    var emphasis = false

    init(_ text: String, tone: Tone, symbol: String? = nil, emphasis: Bool = false) {
        self.text = text
        self.tone = tone
        self.symbol = symbol
        self.emphasis = emphasis
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol ?? tone.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(tone.color)
                .accessibilityHidden(true)
            Text(text).lineLimit(1).foregroundStyle(tone == .neutral ? AppPalette.inkMuted : tone.color)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, emphasis ? Space.s : 0)
        .frame(minHeight: emphasis ? 24 : 18)
        .background(emphasis ? tone.wash : .clear, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// Status symbol at the start of a row or notice; the words beside it say the same.
struct ToneTile: View {
    let symbol: String
    let tone: Tone
    var size: CGFloat = 20

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.75, weight: .medium))
            .foregroundStyle(tone.color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Symbol on a tinted square: the subject of an empty page, an environment, an account.
struct IconTile: View {
    let symbol: String
    var tone: Tone = .info
    var size: CGFloat = 32

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .medium))
            .foregroundStyle(tone.color)
            .frame(width: size, height: size)
            .background(tone.wash, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// One number with what it counts and over what.
struct Metric: View {
    let label: String
    let value: String
    var unit: String = ""
    var note: String = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(label).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text(value).font(GPType.metric).monospacedDigit()
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .animation(reduceMotion ? nil : Motion.fade, value: value)
                if !unit.isEmpty { Text(unit).font(GPType.body).foregroundStyle(AppPalette.inkMuted) }
            }
            if !note.isEmpty { Text(note).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).lineLimit(1).help(note) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Symbol, title, wrapping second line, then actions that move below when there is no room.
struct ActivityRow<Trailing: View>: View {
    let symbol: String
    var tone: Tone = .neutral
    let title: String
    var metadata: String = ""
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            ToneTile(symbol: symbol, tone: tone).padding(.top, 1)
            FitLine(minLeading: 200) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(title).font(GPType.row).fixedSize(horizontal: false, vertical: true)
                    if !metadata.isEmpty {
                        Text(metadata).font(GPType.body).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: Space.s) { trailing }
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

extension ActivityRow where Trailing == EmptyView {
    init(symbol: String, tone: Tone = .neutral, title: String, metadata: String = "") {
        self.init(symbol: symbol, tone: tone, title: title, metadata: metadata) { EmptyView() }
    }
}

/// Label on the left, value on the right; used in settings and run details.
struct InfoRow: View {
    let label: String
    let value: String
    var monospaced = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.l) {
            Text(label).foregroundStyle(AppPalette.inkMuted)
            Spacer(minLength: Space.s)
            Text(value).monospacedDigit()
                .font(monospaced ? GPType.mono : GPType.body)
                .multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .font(GPType.body)
        .frame(minHeight: 24)
    }
}

// MARK: - Empty, loading, notices

struct EmptyState<Action: View>: View {
    let symbol: String
    let title: String
    let message: String
    var tone = Tone.info
    @ViewBuilder let action: Action

    var body: some View {
        VStack(spacing: Space.l) {
            IconTile(symbol: symbol, tone: tone, size: 56)
            VStack(spacing: 6) {
                Text(title).font(GPType.inspector)
                Text(message).font(GPType.body).foregroundStyle(AppPalette.inkMuted).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            action
        }
        .frame(maxWidth: 440)
        .padding(Space.xxl)
        .frame(maxWidth: .infinity)
    }
}

extension EmptyState where Action == EmptyView {
    init(symbol: String, title: String, message: String) {
        self.init(symbol: symbol, title: title, message: message) { EmptyView() }
    }
}

/// Still outline of a row. The words "Đang tải" carry the state, not a pulse.
struct SkeletonRow: View {
    var body: some View {
        HStack(spacing: Space.m) {
            Circle().frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: Space.s) {
                RoundedRectangle(cornerRadius: 4).frame(maxWidth: 220).frame(height: 11)
                RoundedRectangle(cornerRadius: 4).frame(maxWidth: 340).frame(height: 9)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(AppPalette.subtleFill)
        .padding(.vertical, Space.m)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Đang tải")
    }
}

/// A notice inside the page with the action that fixes it.
struct InlineNotice<Action: View>: View {
    let tone: Tone
    let title: String
    var message: String = ""
    @ViewBuilder let action: Action

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            ToneTile(symbol: tone.symbol, tone: tone).padding(.top, 1)
            FitLine(minLeading: 280) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(title).font(GPType.control).fixedSize(horizontal: false, vertical: true)
                    if !message.isEmpty {
                        Text(message).font(GPType.body).foregroundStyle(AppPalette.inkMuted).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: Space.s) { action }
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .background(tone.wash, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

extension InlineNotice where Action == EmptyView {
    init(tone: Tone, title: String, message: String = "") {
        self.init(tone: tone, title: title, message: message) { EmptyView() }
    }
}

/// Floats over the page and never takes focus.
struct Toast: View {
    let text: String
    let tone: Tone
    let busy: Bool
    let dismiss: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: Space.m) {
            if busy { ProgressView().controlSize(.small) } else { ToneTile(symbol: tone.symbol, tone: tone) }
            Text(text).font(GPType.body).lineLimit(4).textSelection(.enabled)
            IconButton(label: "Đóng thông báo", symbol: "xmark", action: dismiss)
        }
        .padding(.leading, Space.l)
        .padding(.trailing, Space.s)
        .padding(.vertical, Space.s)
        .insetSurface()
        .shadow(color: .black.opacity(scheme == .dark ? 0.30 : 0.14), radius: 12, y: 4)
        .frame(maxWidth: 620)
    }
}

// MARK: - Inputs

/// Visible label, field, then help or error directly under it.
struct LabeledInput<Field: View>: View {
    let label: String
    var help: String = ""
    var error: String = ""
    @ViewBuilder let field: Field

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(label).font(GPType.control)
            field
            if !error.isEmpty {
                Label(error, systemImage: "exclamationmark.circle.fill").font(GPType.meta)
                    .foregroundStyle(AppPalette.red).fixedSize(horizontal: false, vertical: true)
            } else if !help.isEmpty {
                Text(help).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Label in a fixed column, control beside it, explanation below the control.
struct FieldRow<Field: View>: View {
    let label: String
    var help: String = ""
    @ViewBuilder let field: Field

    var body: some View {
        HStack(alignment: .top, spacing: Space.l) {
            Text(label).font(GPType.control).frame(width: 160, alignment: .leading).frame(minHeight: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: Space.s) { field }.frame(minHeight: 32)
                if !help.isEmpty {
                    Text(help).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Space.xs)
    }
}

/// Field that shows its own focus. The label is spoken; the visible one is beside it.
struct TextInput: View {
    let label: String
    var prompt: String = ""
    var secure = false
    @Binding var text: String
    @FocusState private var focus: Bool

    var body: some View {
        Group {
            if secure { SecureField(label, text: $text, prompt: Text(prompt)) } else { TextField(label, text: $text, prompt: Text(prompt)) }
        }
        .focused($focus)
        .fieldChrome(focused: focus)
    }
}

/// What a switch does on the left, the switch at the right edge.
struct SwitchRow: View {
    let title: String
    var detail: String = ""
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title).font(GPType.control)
                if !detail.isEmpty {
                    Text(detail).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
            Toggle(isOn: $isOn) { Text(title) }
                .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(AppPalette.switchOn)
                .accessibilityHint(detail)
        }
        .frame(minHeight: 40)
    }
}

/// Title of a pull-down drawn like the other buttons.
struct MenuLabel: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(AppPalette.inkMuted)
                .accessibilityHidden(true)
        }
    }
}

/// A pop-up choice drawn like the other controls: the button shows the current value.
struct ChoiceMenu<Value: Hashable, Items: View>: View {
    let label: String
    let value: String
    @Binding var selection: Value
    @ViewBuilder let items: Items

    var body: some View {
        Menu {
            Picker(label, selection: $selection) { items }.pickerStyle(.inline).labelsHidden()
        } label: { MenuLabel(value) }
            .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden)
            .lineLimit(1)
            .accessibilityLabel(label).accessibilityValue(value)
    }
}

struct PasswordInput: View {
    let placeholder: String
    @Binding var text: String
    @State private var visible = false
    @FocusState private var focus: Bool

    var body: some View {
        HStack(spacing: Space.s) {
            Group {
                if visible { TextField(placeholder, text: $text) } else { SecureField(placeholder, text: $text) }
            }
            .textContentType(.password)
            .focused($focus)
            Button {
                visible.toggle()
                focus = true
            } label: {
                Image(systemName: visible ? "eye.slash" : "eye").foregroundStyle(AppPalette.inkMuted)
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(visible ? "Ẩn mật khẩu" : "Hiện mật khẩu")
            .accessibilityLabel(visible ? "Ẩn mật khẩu" : "Hiện mật khẩu")
            .padding(.trailing, -Space.s)
        }
        .fieldChrome(focused: focus)
    }
}

/// Search inside a page.
struct SearchInput: View {
    let label: String
    let prompt: String
    @Binding var text: String
    @FocusState private var focus: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(AppPalette.inkMuted)
                .accessibilityHidden(true)
            TextField(label, text: $text, prompt: Text(prompt)).focused($focus)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(AppPalette.inkMuted)
                        .frame(width: 24, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Xóa tìm kiếm").accessibilityLabel("Xóa tìm kiếm")
                .padding(.trailing, -6)
            }
        }
        .fieldChrome(focused: focus)
    }
}

// MARK: - Motion

/// What has already been shown once in this session.
@MainActor
enum Played {
    private static var keys: Set<String> = []

    static func has(_ key: String) -> Bool { keys.contains(key) }

    /// Marked after the movement, so everything that started together finishes together.
    static func markLater(_ key: String) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1100))
            keys.insert(key)
        }
    }
}

/// The first eight rows arrive one after another the first time a page shows data, the rest
/// together with the eighth, then never again: neither the 10-second refresh nor coming back to the page replays it.
private struct Entrance: ViewModifier {
    let key: String
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        let visible = shown || Played.has(key)
        content
            .opacity(visible ? 1 : 0)
            .offset(y: visible || reduceMotion ? 0 : 8)
            .onAppear {
                guard !visible else { return }
                withAnimation(reduceMotion ? Motion.fade : Motion.enter.delay(Double(min(index, 7)) * Motion.staggerStep)) { shown = true }
                if index == 0 { Played.markLater(key) }
            }
    }
}

/// A page rises a few points as it fades in. It starts partly visible, so there is no blank frame.
private struct PageRise: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0.25)
            .offset(y: shown || reduceMotion ? 0 : 7)
            .onAppear { withAnimation(reduceMotion ? Motion.fade : Motion.page) { shown = true } }
    }
}

/// New content of the same place, such as another filter or another selected row, fades in.
private struct FadeOnChange<Value: Equatable>: ViewModifier {
    let value: Value
    @State private var shown = true

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0.2)
            .onChange(of: value) {
                shown = false
                withAnimation(Motion.fade) { shown = true }
            }
    }
}

extension View {
    func entrance(_ key: String, index: Int = 0) -> some View { modifier(Entrance(key: key, index: index)) }
    func pageRise() -> some View { modifier(PageRise()) }
    func fadeOnChange(of value: some Equatable) -> some View { modifier(FadeOnChange(value: value)) }
}
