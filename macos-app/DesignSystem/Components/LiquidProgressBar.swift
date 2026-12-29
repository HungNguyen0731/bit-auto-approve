import SwiftUI

/// Progress that is really known, or an honest "working" when it is not. The wave and highlight
/// live only inside the finished part, so they can never suggest more than has been done.
struct LiquidProgressBar: View {
    /// nil when the total is unknown.
    let fraction: Double?
    var active = true
    var height: CGFloat = 10
    var label = "Tiến độ"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Ambient(active: active, period: 2.4) { phase in
            LiquidFill(value: fraction ?? 0, known: fraction != nil, moving: active && !reduceMotion, phase: phase)
        }
        .animation(reduceMotion ? nil : Motion.progress, value: fraction)
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(fraction.map { "\(Int(($0 * 100).rounded(.down))) phần trăm" } ?? "Đang xử lý")
        .accessibilityAddTraits(.updatesFrequently)
    }
}

private struct LiquidFill: View, Animatable {
    var value: Double
    let known: Bool
    let moving: Bool
    let phase: Double

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let track = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2)
            context.fill(track, with: .color(AppPalette.controlEdge.opacity(0.28)))
            let colors = Gradient(colors: [Brand.electric, Brand.primary, Brand.indigo])
            guard known else {
                // A band that travels: movement without a number.
                let width = size.width * 0.32, x = (size.width + width) * phase - width
                context.clip(to: track)
                context.fill(Path(roundedRect: CGRect(x: x, y: 0, width: width, height: size.height), cornerRadius: size.height / 2),
                             with: .linearGradient(colors, startPoint: CGPoint(x: x, y: 0), endPoint: CGPoint(x: x + width, y: 0)))
                return
            }
            guard value > 0 else { return }
            let width = max(size.height, size.width * min(1, value))
            let done = Path(roundedRect: CGRect(x: 0, y: 0, width: width, height: size.height), cornerRadius: size.height / 2)
            context.drawLayer { glow in
                glow.addFilter(.blur(radius: 5))
                glow.fill(Path(ellipseIn: CGRect(x: width - size.height * 1.4, y: -1, width: size.height * 1.6, height: size.height + 2)),
                          with: .color(Brand.electric.opacity(moving ? 0.55 : 0.25)))
            }
            context.clip(to: done)
            context.fill(done, with: .linearGradient(colors, startPoint: .zero, endPoint: CGPoint(x: width, y: 0)))
            guard moving else { return }
            var wave = Path()
            wave.move(to: CGPoint(x: 0, y: size.height))
            for x in stride(from: CGFloat(0), through: width + 4, by: 4) {
                wave.addLine(to: CGPoint(x: x, y: size.height * (0.55 + 0.16 * sin(x / 18 + phase * 2 * .pi))))
            }
            wave.addLine(to: CGPoint(x: width + 4, y: size.height))
            wave.closeSubpath()
            context.fill(wave, with: .color(.white.opacity(0.16)))
            let shine = width * 0.3, x = (width + shine) * phase - shine
            context.fill(Path(CGRect(x: x, y: 0, width: shine, height: size.height)),
                         with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(0.32), .white.opacity(0)]),
                                               startPoint: CGPoint(x: x, y: 0), endPoint: CGPoint(x: x + shine, y: 0)))
        }
    }
}

/// The same progress at the size of an icon, for the sidebar.
struct CircularUpdateProgress: View {
    let fraction: Double?
    var active = true
    var size: CGFloat = 16
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Ambient(active: active && fraction == nil, period: 1.4) { phase in
            ZStack {
                Circle().stroke(AppPalette.controlEdge.opacity(0.35), lineWidth: 2)
                Circle().trim(from: 0, to: fraction ?? 0.28)
                    .stroke(AppPalette.blue, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90 + (fraction == nil ? phase * 360 : 0)))
            }
            .padding(1)
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : Motion.progress, value: fraction)
        .accessibilityHidden(true)
    }
}
