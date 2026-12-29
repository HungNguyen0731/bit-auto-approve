import SwiftUI

/// The package on its way to the Mac. Its movement follows the real stage: it receives while
/// downloading, is scanned while verifying, settles while installing, and rests otherwise.
struct UpdateIllustration: View {
    enum Scene: Equatable { case searching, resting, receiving, scanning, settling, restarting, done, failed }

    let scene: Scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var landed = false

    private var moves: Bool { ![.resting, .done, .failed].contains(scene) }

    var body: some View {
        ZStack {
            Ambient(active: moves, period: scene == .restarting ? 1.6 : 3) { phase in
                Canvas { context, size in draw(context, size, phase) }
            }
            if scene == .done || scene == .failed {
                Image(systemName: scene == .done ? "checkmark" : "exclamationmark")
                    .font(.system(size: 17, weight: .bold)).foregroundStyle(AppPalette.onFill)
                    .frame(width: 38, height: 38)
                    .background(scene == .done ? AppPalette.switchOn : AppPalette.dangerFill, in: Circle())
                    .overlay(Circle().strokeBorder(AppPalette.surface, lineWidth: 3))
                    .scaleEffect(landed || reduceMotion ? 1 : 0.4)
                    .opacity(landed || reduceMotion ? 1 : 0)
                    .offset(x: 34, y: 28)
                    .onAppear { withAnimation(reduceMotion ? nil : Motion.marker.delay(0.12)) { landed = true } }
                    .onDisappear { landed = false }
            }
        }
        .frame(width: 260, height: 150)
        .animation(reduceMotion ? nil : Motion.page, value: scene)
        .accessibilityHidden(true)
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, _ phase: Double) {
        let turn = phase * 2 * .pi
        let center = CGPoint(x: size.width / 2, y: size.height / 2 + 6)

        // Depth: two soft sheets behind the package.
        for (offset, angle, color) in [(CGFloat(-10), -9.0, Brand.electric), (8, 8.0, Brand.purple)] {
            var sheet = context
            sheet.translateBy(x: center.x + offset, y: center.y - 6)
            sheet.rotate(by: .degrees(angle + (moves ? sin(turn) * 1.2 : 0)))
            let shape = Path(roundedRect: CGRect(x: -58, y: -44, width: 116, height: 88), cornerRadius: 20)
            sheet.fill(shape, with: .color(color.opacity(0.13)))
            sheet.stroke(shape, with: .color(color.opacity(0.28)), lineWidth: 1)
        }

        // Orbit with the two ends of the transfer on it.
        let orbit = CGRect(x: center.x - 112, y: center.y - 30, width: 224, height: 72)
        context.stroke(Path(ellipseIn: orbit), with: .color(AppPalette.controlEdge.opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [3, 5]))
        for (start, color) in [(0.15, Brand.mint), (0.62, Brand.electric)] {
            let angle = (start + (moves ? phase : 0)) * 2 * .pi
            let dot = CGPoint(x: orbit.midX + cos(angle) * orbit.width / 2, y: orbit.midY + sin(angle) * orbit.height / 2)
            context.fill(Path(ellipseIn: CGRect(x: dot.x - 4, y: dot.y - 4, width: 8, height: 8)), with: .color(color))
        }

        let float = scene == .settling ? 5 : (moves ? sin(turn) * 3 : 0)
        let box = CGPoint(x: center.x, y: center.y + float)
        if scene == .receiving {
            for index in 0..<7 {
                let way = (phase + Double(index) / 7).truncatingRemainder(dividingBy: 1)
                let side = CGFloat(index - 3) * 13 * (1 - way * 0.8)
                let dot = CGRect(x: box.x + side - 1.5, y: 6 + way * (box.y - 34), width: 3, height: 7)
                context.fill(Path(roundedRect: dot, cornerRadius: 1.5), with: .color(Brand.electric.opacity(0.75 * sin(way * .pi))))
            }
        }
        package(context, at: box)

        switch scene {
        case .receiving, .resting:
            let drop = scene == .receiving ? sin(phase * .pi) * 8 : 4
            arrow(context, at: CGPoint(x: box.x, y: box.y - 46 + drop))
        case .scanning, .searching:
            let y = box.y - 34 + (1 - cos(turn)) / 2 * 66
            let line = CGRect(x: box.x - 50, y: y, width: 100, height: 2)
            context.fill(Path(roundedRect: line.insetBy(dx: 0, dy: -5), cornerRadius: 6), with: .color(Brand.mint.opacity(0.16)))
            context.fill(Path(roundedRect: line, cornerRadius: 1), with: .color(Brand.mint))
        case .restarting:
            var ring = Path()
            ring.addArc(center: box, radius: 54, startAngle: .radians(turn), endAngle: .radians(turn + 4.4), clockwise: false)
            context.stroke(ring, with: .color(Brand.electric), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        case .settling, .done, .failed:
            break
        }
    }

    /// A small isometric box, so it reads as an object and not an icon.
    private func package(_ context: GraphicsContext, at c: CGPoint) {
        let w: CGFloat = 34, h: CGFloat = 17, d: CGFloat = 34
        func shape(_ points: [CGPoint]) -> Path { Path { $0.addLines(points); $0.closeSubpath() } }
        let shadow = CGRect(x: c.x - 40, y: c.y + 32, width: 80, height: 14)
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 7))
            layer.fill(Path(ellipseIn: shadow), with: .color(Brand.indigo.opacity(0.35)))
        }
        let top = CGPoint(x: c.x, y: c.y - 30), left = CGPoint(x: c.x - w, y: c.y - 30 + h), right = CGPoint(x: c.x + w, y: c.y - 30 + h)
        let front = CGPoint(x: c.x, y: c.y - 30 + 2 * h)
        func down(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: p.y + d) }
        context.fill(shape([left, front, down(front), down(left)]),
                     with: .linearGradient(Gradient(colors: [Brand.primary, Brand.indigo]), startPoint: left, endPoint: down(front)))
        context.fill(shape([front, right, down(right), down(front)]),
                     with: .linearGradient(Gradient(colors: [Brand.indigo, Brand.indigo.opacity(0.78)]), startPoint: front, endPoint: down(right)))
        context.fill(shape([top, right, front, left]),
                     with: .linearGradient(Gradient(colors: [Brand.electric.opacity(0.95), Brand.purple]), startPoint: left, endPoint: right))
        // Tape across the lid and down the front.
        func mid(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
        let tape = [mid(top, right, 0.4), mid(top, right, 0.6), mid(left, front, 0.6), mid(left, front, 0.4)]
        context.fill(shape(tape), with: .color(.white.opacity(0.42)))
        context.fill(shape([tape[3], tape[2], CGPoint(x: tape[2].x, y: tape[2].y + 11), CGPoint(x: tape[3].x, y: tape[3].y + 11)]),
                     with: .color(.white.opacity(0.28)))
    }

    private func arrow(_ context: GraphicsContext, at p: CGPoint) {
        var path = Path()
        path.move(to: CGPoint(x: p.x, y: p.y - 14))
        path.addLine(to: CGPoint(x: p.x, y: p.y + 6))
        path.move(to: CGPoint(x: p.x - 8, y: p.y - 2))
        path.addLine(to: CGPoint(x: p.x, y: p.y + 6))
        path.addLine(to: CGPoint(x: p.x + 8, y: p.y - 2))
        context.stroke(path, with: .color(AppPalette.blue), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
    }
}
