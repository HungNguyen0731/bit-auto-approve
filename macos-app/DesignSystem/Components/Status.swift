import AppKit
import SwiftUI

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
        .padding(.horizontal, emphasis ? 10 : 0)
        .frame(minHeight: emphasis ? 24 : 18)
        .background(emphasis ? tone.wash : .clear, in: Capsule())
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
            if !label.isEmpty { Text(label).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).lineLimit(1) }
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text(value).font(GPType.metric).monospacedDigit()
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .animation(reduceMotion ? nil : Motion.number, value: value)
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
