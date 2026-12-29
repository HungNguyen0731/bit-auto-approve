import AppKit
import SwiftUI

// MARK: - Surfaces

extension View {
    /// The card: opaque, a hairline and a soft shadow. Dense content always sits on this,
    /// never on glass.
    func insetSurface(_ radius: CGFloat = Radius.card) -> some View { modifier(CardSurface(radius: radius)) }

    /// A card that answers the pointer, for cards that open something.
    func liftingCard(_ hovering: Bool, radius: CGFloat = Radius.card) -> some View {
        modifier(CardSurface(radius: radius, raised: hovering))
    }

    /// Floating glass: Liquid Glass where the system has it, a material before that, and an
    /// opaque surface when Reduce Transparency is on.
    func glassPanel(_ radius: CGFloat = Radius.band) -> some View { modifier(GlassPanel(radius: radius)) }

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

private struct CardSurface: ViewModifier {
    let radius: CGFloat
    var raised = false
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let dark = scheme == .dark
        content
            .background {
                shape.fill(AppPalette.surface)
                    .shadow(color: .black.opacity(dark ? 0.28 : raised ? 0.10 : 0.045), radius: raised ? 14 : 6, y: raised ? 6 : 2)
            }
            .overlay(shape.strokeBorder(raised ? AppPalette.controlEdge : AppPalette.hairline).allowsHitTesting(false))
    }
}

private struct GlassPanel: ViewModifier {
    let radius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if opaque {
            content.background(AppPalette.surface, in: shape).overlay(shape.strokeBorder(AppPalette.controlEdge))
                .shadow(color: .black.opacity(0.18), radius: 20, y: 8)
        } else if #available(macOS 26, *) {
            content.background(AppPalette.surface.opacity(0.9), in: shape).glassEffect(.regular, in: shape)
                .shadow(color: .black.opacity(scheme == .dark ? 0.40 : 0.14), radius: 24, y: 10)
        } else {
            content.background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.08)))
                .shadow(color: .black.opacity(scheme == .dark ? 0.40 : 0.16), radius: 24, y: 10)
        }
    }
}

/// Behind-window vibrancy of a source list. Falls back to the opaque ground colour.
struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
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
