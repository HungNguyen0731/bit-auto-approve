import AppKit
import SwiftUI

// MARK: - Empty, loading, notices

struct EmptyState<Action: View>: View {
    let symbol: String
    let title: String
    let message: String
    var tone = Tone.info
    /// A drawing of the situation; without one the symbol stands alone.
    var art: Art?
    @ViewBuilder let action: Action

    var body: some View {
        VStack(spacing: Space.l) {
            if let art { Illustration(art: art, tone: tone).frame(width: 176, height: 120) } else {
                IconTile(symbol: symbol, tone: tone, size: 56)
            }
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
    init(symbol: String, title: String, message: String, tone: Tone = .info, art: Art? = nil) {
        self.init(symbol: symbol, title: title, message: message, tone: tone, art: art) { EmptyView() }
    }
}

/// Outline of a row while the first data arrives. The light passes at most four times;
/// after that the wait is long enough for the words to matter more than the movement.
struct SkeletonRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var swept = false

    var body: some View {
        HStack(spacing: Space.m) {
            Circle().frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: Space.s) {
                RoundedRectangle(cornerRadius: 4).frame(maxWidth: 220).frame(height: 11)
                RoundedRectangle(cornerRadius: 4).frame(maxWidth: 340).frame(height: 9)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(AppPalette.hairline)
        .opacity(swept ? 0.55 : 1)
        .padding(.vertical, Space.m)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.8).repeatCount(8, autoreverses: true)) { swept = true }
        }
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
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(tone.vivid.opacity(0.22)).allowsHitTesting(false))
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

    var body: some View {
        HStack(spacing: Space.m) {
            if busy { ProgressView().controlSize(.small) } else { ToneTile(symbol: tone.symbol, tone: tone) }
            Text(text).font(GPType.body).lineLimit(4).textSelection(.enabled)
            IconButton(label: "Đóng thông báo", symbol: "xmark", action: dismiss)
        }
        .padding(.leading, Space.l)
        .padding(.trailing, Space.s)
        .padding(.vertical, Space.s)
        .glassPanel(Radius.card)
        .frame(maxWidth: 620)
    }
}
