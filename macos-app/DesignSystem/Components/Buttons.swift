import AppKit
import SwiftUI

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
                .pressScale(configuration.isPressed)
                .animation(Motion.hover, value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

private struct PressScale: ViewModifier {
    let pressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.scaleEffect(pressed && !reduceMotion ? Motion.pressScale : 1)
            .animation(pressed ? Motion.press : Motion.release, value: pressed)
    }
}

extension View {
    func pressScale(_ pressed: Bool) -> some View { modifier(PressScale(pressed: pressed)) }
}

/// Only the press answer, for cards that draw their own surface.
struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .pressScale(configuration.isPressed)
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
                .pressScale(configuration.isPressed)
                .animation(Motion.hover, value: hovering)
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
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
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


/// Copies text and says so in place for a moment.
struct CopyButton: View {
    let title: String
    let text: () -> String
    @State private var copied = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text(), forType: .string)
            copied = true
        } label: {
            Label(copied ? "Đã sao chép" : title, systemImage: copied ? "checkmark" : "doc.on.doc")
                .contentTransition(.opacity)
        }
        .animation(Motion.fade, value: copied)
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}
