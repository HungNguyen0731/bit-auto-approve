import SwiftUI

/// Every situation the app draws. All drawings share one language on a 176 × 120 board:
/// round 2.5-point lines, one paper plate with a hairline, hollow commit nodes and a single
/// saturated accent that carries the state.
enum Art {
    case workflow, approval, success, noPullRequests, emptyQueue, serverOff, vpn, worker, retry
    case repository, noResults, deploy
}

struct Illustration: View {
    let art: Art
    var tone: Tone = .info
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 176, size.height / 120)
            context.translateBy(x: (size.width - 176 * scale) / 2, y: (size.height - 120 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            Sketch(context: context, accent: tone.vivid).draw(art)
        }
        .scaleEffect(shown || reduceMotion ? 1 : 0.94)
        .opacity(shown ? 1 : 0)
        .onAppear { withAnimation(reduceMotion ? Motion.fade : .spring(response: 0.55, dampingFraction: 0.82)) { shown = true } }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// The shared strokes of the drawings.
struct Sketch {
    let context: GraphicsContext
    let accent: Color
    private let pen = StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
    private let faint = AppPalette.controlEdge

    func draw(_ art: Art) {
        halo()
        switch art {
        case .workflow, .noPullRequests: branches(merged: art == .workflow)
        case .approval: approval()
        case .success: success()
        case .emptyQueue: queue()
        case .serverOff: server()
        case .vpn: tunnel()
        case .worker: worker()
        case .retry: retry()
        case .repository: repository()
        case .noResults: search()
        case .deploy: deploy()
        }
    }

    // MARK: strokes

    private func halo() {
        context.fill(Path(ellipseIn: CGRect(x: 18, y: 0, width: 140, height: 120)),
                     with: .radialGradient(Gradient(colors: [accent.opacity(0.16), accent.opacity(0)]),
                                           center: CGPoint(x: 88, y: 60), startRadius: 4, endRadius: 68))
    }

    func plate(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, radius: CGFloat = 10) {
        let path = Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: radius, style: .continuous)
        var shadowed = context
        shadowed.addFilter(.shadow(color: .black.opacity(0.10), radius: 5, y: 3))
        shadowed.fill(path, with: .color(AppPalette.raised))
        context.stroke(path, with: .color(faint), lineWidth: 1.25)
    }

    func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ color: Color? = nil, height: CGFloat = 5) {
        context.fill(Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: height / 2),
                     with: .color(color ?? faint))
    }

    func line(_ color: Color, dash: [CGFloat] = [], _ build: (inout Path) -> Void) {
        var path = Path()
        build(&path)
        var style = pen
        style.dash = dash
        context.stroke(path, with: .color(color), style: style)
    }

    func node(_ x: CGFloat, _ y: CGFloat, _ color: Color, filled: Bool = false, radius: CGFloat = 5) {
        let circle = Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        context.fill(circle, with: .color(filled ? color : AppPalette.raised))
        context.stroke(circle, with: .color(color), lineWidth: 2.5)
    }

    func badge(_ x: CGFloat, _ y: CGFloat, _ color: Color, radius: CGFloat = 13, mark: Mark = .check) {
        context.fill(Path(ellipseIn: CGRect(x: x - radius - 3, y: y - radius - 3, width: radius * 2 + 6, height: radius * 2 + 6)),
                     with: .color(AppPalette.surface))
        context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)), with: .color(color))
        let u = radius / 13
        line(.white) { path in
            switch mark {
            case .check:
                path.move(to: CGPoint(x: x - 5.5 * u, y: y + 0.5 * u))
                path.addLine(to: CGPoint(x: x - 1.5 * u, y: y + 4.5 * u))
                path.addLine(to: CGPoint(x: x + 6 * u, y: y - 4 * u))
            case .cross:
                path.move(to: CGPoint(x: x - 4 * u, y: y - 4 * u)); path.addLine(to: CGPoint(x: x + 4 * u, y: y + 4 * u))
                path.move(to: CGPoint(x: x + 4 * u, y: y - 4 * u)); path.addLine(to: CGPoint(x: x - 4 * u, y: y + 4 * u))
            case .alert:
                path.move(to: CGPoint(x: x, y: y - 6 * u)); path.addLine(to: CGPoint(x: x, y: y + 1 * u))
                path.move(to: CGPoint(x: x, y: y + 6 * u)); path.addLine(to: CGPoint(x: x, y: y + 6.1 * u))
            }
        }
    }

    enum Mark { case check, cross, alert }

    // MARK: drawings

    private func branches(merged: Bool) {
        line(Brand.primary) { $0.move(to: CGPoint(x: 18, y: 78)); $0.addLine(to: CGPoint(x: 158, y: 78)) }
        line(merged ? Brand.purple : faint, dash: merged ? [] : [2, 7]) { path in
            path.move(to: CGPoint(x: 44, y: 78))
            path.addCurve(to: CGPoint(x: 76, y: 34), control1: CGPoint(x: 62, y: 78), control2: CGPoint(x: 58, y: 34))
            path.addLine(to: CGPoint(x: 100, y: 34))
            path.addCurve(to: CGPoint(x: 134, y: 78), control1: CGPoint(x: 118, y: 34), control2: CGPoint(x: 114, y: 78))
        }
        node(22, 78, Brand.primary); node(44, 78, Brand.primary); node(88, 78, Brand.primary)
        node(88, 34, merged ? Brand.purple : faint)
        badge(140, 78, Brand.emerald)
    }

    private func approval() {
        plate(44, 14, 88, 90)
        bar(58, 30, 34, Brand.electric); bar(58, 44, 60); bar(58, 56, 48); bar(58, 68, 56); bar(58, 84, 28)
        line(Brand.primary) { path in
            path.move(to: CGPoint(x: 10, y: 60)); path.addLine(to: CGPoint(x: 34, y: 60))
        }
        node(12, 60, Brand.primary)
        badge(130, 92, Brand.emerald, radius: 16)
    }

    private func success() {
        line(Brand.mint) { path in
            path.addArc(center: CGPoint(x: 88, y: 60), radius: 42, startAngle: .degrees(-60), endAngle: .degrees(230), clockwise: false)
        }
        badge(88, 60, Brand.emerald, radius: 28)
        node(114, 25, Brand.mint, filled: true, radius: 4)
        node(34, 26, Brand.electric, radius: 3.5); node(146, 84, Brand.purple, radius: 3.5); node(38, 98, Brand.amber, radius: 3)
    }

    private func queue() {
        for (index, x) in [22, 68, 114].enumerated() {
            plate(CGFloat(x), 42, 38, 36, radius: 9)
            bar(CGFloat(x) + 9, 54, 20, index == 0 ? Brand.electric : nil); bar(CGFloat(x) + 9, 64, 13)
        }
        for x in [60, 106] as [CGFloat] {
            line(faint, dash: [1, 5]) { $0.move(to: CGPoint(x: x + 1, y: 60)); $0.addLine(to: CGPoint(x: x + 7, y: 60)) }
        }
        line(Brand.primary) { path in
            path.move(to: CGPoint(x: 41, y: 92)); path.addLine(to: CGPoint(x: 133, y: 92))
        }
        node(41, 92, Brand.primary); node(87, 92, Brand.primary); badge(133, 92, Brand.emerald, radius: 10)
    }

    private func server() {
        for y in [22, 50] as [CGFloat] {
            plate(42, y, 74, 24, radius: 7)
            node(54, y + 12, y == 22 ? accent : faint, filled: true, radius: 3)
            bar(66, y + 9.5, 36)
        }
        line(faint) { $0.move(to: CGPoint(x: 79, y: 76)); $0.addLine(to: CGPoint(x: 79, y: 90)) }
        line(faint, dash: [3, 6]) { path in
            path.move(to: CGPoint(x: 40, y: 98)); path.addLine(to: CGPoint(x: 118, y: 98))
        }
        badge(124, 72, accent, radius: 16, mark: .cross)
    }

    private func tunnel() {
        line(Brand.primary) { path in
            path.addArc(center: CGPoint(x: 88, y: 84), radius: 58, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        }
        line(Brand.electric.opacity(0.55)) { path in
            path.addArc(center: CGPoint(x: 88, y: 84), radius: 42, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        }
        plate(68, 48, 40, 36, radius: 10)
        line(accent) { path in
            path.addArc(center: CGPoint(x: 88, y: 48), radius: 11, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        }
        node(88, 63, accent, filled: true, radius: 3.5)
        line(accent) { $0.move(to: CGPoint(x: 88, y: 66)); $0.addLine(to: CGPoint(x: 88, y: 73)) }
        node(30, 84, Brand.primary); node(146, 84, Brand.primary)
        line(faint) { $0.move(to: CGPoint(x: 14, y: 96)); $0.addLine(to: CGPoint(x: 162, y: 96)) }
    }

    private func worker() {
        plate(36, 20, 104, 66)
        bar(36 + 12, 32, 26, Brand.electric); bar(48, 44, 60); bar(48, 55, 44); bar(48, 66, 20, accent)
        line(faint) { $0.move(to: CGPoint(x: 26, y: 96)); $0.addLine(to: CGPoint(x: 150, y: 96)) }
        line(accent) { path in
            path.addArc(center: CGPoint(x: 128, y: 76), radius: 17, startAngle: .degrees(-50), endAngle: .degrees(210), clockwise: false)
        }
        node(128, 76, accent, filled: true, radius: 6)
    }

    private func retry() {
        line(accent) { path in
            path.addArc(center: CGPoint(x: 88, y: 60), radius: 38, startAngle: .degrees(-40), endAngle: .degrees(250), clockwise: false)
        }
        line(accent) { path in
            path.move(to: CGPoint(x: 120, y: 22)); path.addLine(to: CGPoint(x: 118, y: 37)); path.addLine(to: CGPoint(x: 133, y: 38))
        }
        badge(88, 60, accent, radius: 20, mark: .alert)
        node(26, 60, faint); node(150, 60, faint)
    }

    private func repository() {
        plate(36, 26, 104, 72)
        line(Brand.electric) { path in
            path.move(to: CGPoint(x: 36, y: 40)); path.addLine(to: CGPoint(x: 36, y: 24))
            path.addQuadCurve(to: CGPoint(x: 44, y: 18), control: CGPoint(x: 36, y: 18))
            path.addLine(to: CGPoint(x: 70, y: 18)); path.addLine(to: CGPoint(x: 78, y: 26))
        }
        line(Brand.primary) { $0.move(to: CGPoint(x: 62, y: 80)); $0.addLine(to: CGPoint(x: 62, y: 46)) }
        line(Brand.purple) { path in
            path.move(to: CGPoint(x: 62, y: 72))
            path.addCurve(to: CGPoint(x: 88, y: 50), control1: CGPoint(x: 62, y: 58), control2: CGPoint(x: 88, y: 66))
        }
        node(62, 80, Brand.primary); node(62, 44, Brand.primary); node(88, 48, Brand.purple)
        bar(104, 46, 24); bar(104, 58, 18); bar(104, 78, 24)
    }

    private func search() {
        plate(28, 22, 88, 72)
        bar(42, 38, 40); bar(42, 52, 56); bar(42, 66, 30);
        context.fill(Path(ellipseIn: CGRect(x: 84, y: 44, width: 46, height: 46)), with: .color(AppPalette.surface))
        line(Brand.primary) { $0.addEllipse(in: CGRect(x: 86, y: 46, width: 42, height: 42)) }
        line(Brand.primary) { $0.move(to: CGPoint(x: 123, y: 83)); $0.addLine(to: CGPoint(x: 138, y: 98)) }
        line(faint) { $0.move(to: CGPoint(x: 99, y: 67)); $0.addLine(to: CGPoint(x: 115, y: 67)) }
    }

    private func deploy() {
        for (index, y) in [16, 48, 80].enumerated() {
            plate(96, CGFloat(y), 56, 24, radius: 7)
            let color = [Brand.electric, Brand.purple, Brand.emerald][index]
            node(108, CGFloat(y) + 12, color, filled: true, radius: 3.5); bar(118, CGFloat(y) + 9.5, 22)
            line(color.opacity(0.8)) { path in
                path.move(to: CGPoint(x: 34, y: 60))
                path.addCurve(to: CGPoint(x: 92, y: CGFloat(y) + 12), control1: CGPoint(x: 64, y: 60), control2: CGPoint(x: 58, y: CGFloat(y) + 12))
            }
        }
        node(28, 60, Brand.primary, filled: true, radius: 8)
    }
}
