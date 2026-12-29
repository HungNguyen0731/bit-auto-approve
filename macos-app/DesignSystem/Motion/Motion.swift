import SwiftUI

/// The one set of timings. Interactions answer in under 160 ms, content settles in under
/// 350 ms, and leaving is always quicker than arriving. Data refreshes start no animation
/// beyond the values that changed.
enum Motion {
    static let press = Animation.easeOut(duration: 0.12)
    static let hover = Animation.easeOut(duration: 0.15)
    static let release = Animation.spring(response: 0.26, dampingFraction: 0.72)
    static let fade = Animation.easeOut(duration: 0.18)
    static let page = Animation.easeOut(duration: 0.24)
    static let expand = Animation.spring(response: 0.30, dampingFraction: 0.90)
    static let enter = Animation.spring(response: 0.38, dampingFraction: 0.86)
    static let sidebar = Animation.spring(response: 0.28, dampingFraction: 0.90)
    static let marker = Animation.spring(response: 0.32, dampingFraction: 0.80)
    static let number = Animation.spring(response: 0.45, dampingFraction: 0.90)
    static let progress = Animation.smooth(duration: 0.35)
    static let draw = Animation.easeInOut(duration: 0.65)
    static let toastIn = Animation.spring(response: 0.30, dampingFraction: 0.82)
    static let toastOut = Animation.easeIn(duration: 0.14)
    static let paletteOut = Animation.easeIn(duration: 0.12)
    static let staggerStep = 0.035
    static let pressScale: CGFloat = 0.98
}

/// A slow loop for something that is really happening. The clock stops when nothing runs,
/// when the window is not the active one, and when Reduce Motion is on.
struct Ambient<Content: View>: View {
    var active: Bool
    /// Seconds for one full turn of the phase.
    var period: Double = 4
    @ViewBuilder let content: (Double) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var windowState

    var body: some View {
        if active, !reduceMotion, windowState != .inactive {
            TimelineView(.animation(minimumInterval: 1.0 / 24)) { timeline in
                content(timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period)
            }
        } else {
            content(0.62)
        }
    }
}
