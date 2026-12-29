import SwiftUI

/// The shape of a short, real series. It is only drawn when there are enough values and
/// they are not all the same, because a flat line says nothing.
struct Sparkline: View {
    let values: [Double]
    var tint = Brand.primary

    static func worthDrawing(_ values: [Double]) -> Bool {
        guard values.count >= 4, let low = values.min(), let high = values.max() else { return false }
        return high > low
    }

    var body: some View {
        Canvas { context, size in
            guard values.count > 1, let high = values.max(), high > 0 else { return }
            let step = size.width / CGFloat(values.count - 1)
            let points = values.enumerated().map {
                CGPoint(x: CGFloat($0.offset) * step, y: 2 + (size.height - 4) * (1 - CGFloat($0.element / high)))
            }
            var line = Path()
            line.addLines(points)
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .linearGradient(Gradient(colors: [tint.opacity(0.22), tint.opacity(0)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}
