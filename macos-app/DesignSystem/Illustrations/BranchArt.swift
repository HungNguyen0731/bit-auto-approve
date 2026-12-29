import AppKit
import SwiftUI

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
