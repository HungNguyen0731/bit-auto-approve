import SwiftUI

extension SystemMood {
    var tone: Tone {
        switch self {
        case .operational: return .success
        case .running: return .info
        case .attention: return .warning
        case .failed: return .danger
        case .offline, .unknown: return .neutral
        }
    }
}

/// The signature drawing: work leaves the main line, is checked and comes back to it.
/// It draws itself once. Signals travel only while a run is really in progress.
struct WorkflowScene: View {
    let mood: SystemMood
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false

    var body: some View {
        let complete = drawn || reduceMotion || Played.has("workflow-scene")
        Ambient(active: mood == .running, period: 5) { phase in
            SceneCanvas(mood: mood, phase: phase, progress: complete ? 1 : 0)
        }
        .animation(Motion.fade, value: mood)
        .onAppear {
            guard !complete else { return }
            withAnimation(.easeInOut(duration: 0.9)) { drawn = true }
            Played.markLater("workflow-scene")
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct SceneCanvas: View, Animatable {
    let mood: SystemMood
    let phase: Double
    var progress: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private struct Track {
        let path: Path
        let color: Color
        let nodes: [CGPoint]
        let merge: CGPoint?
        /// Where along the main line this branch leaves, so it appears after the line does.
        let start: Double
    }

    var body: some View {
        Canvas { context, size in
            let live = mood != .offline && mood != .unknown
            let tracks = tracks(size)
            for (index, track) in tracks.enumerated() {
                let amount = min(max((progress - track.start) / (1 - track.start), 0), 1)
                guard amount > 0 else { continue }
                let path = amount < 1 ? track.path.trimmedPath(from: 0, to: amount) : track.path
                // Disconnected work keeps its shape but loses its colour.
                let color = live ? track.color : AppPalette.controlEdge
                let style = StrokeStyle(lineWidth: index == 0 ? 3 : 2.5, lineCap: .round, lineJoin: .round)
                if live {
                    context.stroke(path, with: .color(color.opacity(0.14)), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                }
                context.stroke(path, with: .color(color.opacity(index == 0 ? 1 : 0.85)), style: style)
                guard amount > 0.98 else { continue }
                if mood == .running { signal(track, index: index, in: context) }
                for point in track.nodes { node(point, color, main: index == 0, in: context) }
            }
            guard progress > 0.98 else { return }
            if mood == .offline { cut(CGPoint(x: size.width * 0.835, y: size.height * 0.60), in: context) }
            for (index, track) in tracks.enumerated() { if let merge = track.merge { finish(merge, index: index, in: context) } }
        }
    }

    private func tracks(_ size: CGSize) -> [Track] {
        func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * size.width, y: y * size.height) }
        func branch(from: Double, up y: Double, flat: ClosedRange<Double>, to: Double) -> Path {
            Path { path in
                path.move(to: point(from, 0.60))
                let rise = (flat.lowerBound - from) * 0.55
                path.addCurve(to: point(flat.lowerBound, y), control1: point(from + rise, 0.60), control2: point(flat.lowerBound - rise, y))
                path.addLine(to: point(flat.upperBound, y))
                let fall = (to - flat.upperBound) * 0.55
                path.addCurve(to: point(to, 0.60), control1: point(flat.upperBound + fall, y), control2: point(to - fall, 0.60))
            }
        }
        return [
            Track(path: Path { $0.move(to: point(0.04, 0.60)); $0.addLine(to: point(0.96, 0.60)) }, color: Brand.primary,
                  nodes: [point(0.06, 0.60), point(0.36, 0.60), point(0.68, 0.60)], merge: nil, start: 0),
            Track(path: branch(from: 0.12, up: 0.20, flat: 0.27...0.37, to: 0.52), color: Brand.purple,
                  nodes: [point(0.28, 0.20), point(0.36, 0.20)], merge: point(0.52, 0.60), start: 0.15),
            Track(path: branch(from: 0.42, up: 0.14, flat: 0.60...0.72, to: 0.90), color: Brand.electric,
                  nodes: [point(0.60, 0.14), point(0.72, 0.14)], merge: point(0.90, 0.60), start: 0.40),
            Track(path: branch(from: 0.20, up: 0.90, flat: 0.34...0.60, to: 0.78), color: Brand.mint,
                  nodes: [point(0.38, 0.90), point(0.56, 0.90)], merge: nil, start: 0.25)
        ]
    }

    /// The gap where the line to the outside is broken.
    private func cut(_ center: CGPoint, in context: GraphicsContext) {
        context.fill(Path(CGRect(x: center.x - 7, y: center.y - 4, width: 14, height: 8)), with: .color(AppPalette.surface))
    }

    private func node(_ center: CGPoint, _ color: Color, main: Bool, in context: GraphicsContext) {
        let radius: CGFloat = main ? 5 : 4.5
        let circle = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        context.fill(circle, with: .color(AppPalette.surface))
        context.stroke(circle, with: .color(color), lineWidth: 2.5)
    }

    private func signal(_ track: Track, index: Int, in context: GraphicsContext) {
        let head = (phase + Double(index) * 0.27).truncatingRemainder(dividingBy: 1)
        let tail = track.path.trimmedPath(from: max(head - 0.14, 0), to: max(head, 0.002))
        context.stroke(tail, with: .color(.white.opacity(0.75)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        guard let point = tail.currentPoint else { return }
        context.fill(Path(ellipseIn: CGRect(x: point.x - 7, y: point.y - 7, width: 14, height: 14)), with: .color(track.color.opacity(0.25)))
        context.fill(Path(ellipseIn: CGRect(x: point.x - 3.5, y: point.y - 3.5, width: 7, height: 7)), with: .color(track.color))
    }

    /// The merges say how it went. The last one is the state of now.
    private func finish(_ center: CGPoint, index: Int, in context: GraphicsContext) {
        let sketch = Sketch(context: context, accent: Brand.primary)
        let last = index == 2
        switch mood {
        case .operational: sketch.badge(center.x, center.y, Brand.emerald, radius: last ? 12 : 9)
        case .running: last ? node(center, Brand.electric, main: true, in: context) : sketch.badge(center.x, center.y, Brand.emerald, radius: 9)
        case .attention: sketch.badge(center.x, center.y, last ? Brand.amber : Brand.emerald, radius: last ? 12 : 9, mark: last ? .alert : .check)
        case .failed: sketch.badge(center.x, center.y, last ? AppPalette.dangerFill : Brand.emerald, radius: last ? 12 : 9, mark: last ? .cross : .check)
        case .offline where last: sketch.badge(center.x, center.y, Brand.amber, radius: 12, mark: .alert)
        case .offline, .unknown: node(center, AppPalette.controlEdge, main: true, in: context)
        }
    }
}
