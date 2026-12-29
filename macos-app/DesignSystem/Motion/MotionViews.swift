import AppKit
import SwiftUI

// MARK: - Motion

/// What has already been shown once in this session.
@MainActor
enum Played {
    private static var keys: Set<String> = []

    static func has(_ key: String) -> Bool { keys.contains(key) }

    /// Marked after the movement, so everything that started together finishes together.
    static func markLater(_ key: String) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1100))
            keys.insert(key)
        }
    }
}

/// The first eight rows arrive one after another the first time a page shows data, the rest
/// together with the eighth, then never again: neither the 10-second refresh nor coming back to the page replays it.
private struct Entrance: ViewModifier {
    let key: String
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        let visible = shown || Played.has(key)
        content
            .opacity(visible ? 1 : 0)
            .offset(y: visible || reduceMotion ? 0 : 8)
            .onAppear {
                guard !visible else { return }
                withAnimation(reduceMotion ? Motion.fade : Motion.enter.delay(Double(min(index, 7)) * Motion.staggerStep)) { shown = true }
                if index == 0 { Played.markLater(key) }
            }
    }
}

/// A page rises a few points as it fades in. It starts partly visible, so there is no blank frame.
private struct PageRise: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0.25)
            .offset(y: shown || reduceMotion ? 0 : 7)
            .onAppear { withAnimation(reduceMotion ? Motion.fade : Motion.page) { shown = true } }
    }
}

/// New content of the same place, such as another filter or another selected row, fades in.
private struct FadeOnChange<Value: Equatable>: ViewModifier {
    let value: Value
    @State private var shown = true

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0.2)
            .onChange(of: value) {
                shown = false
                withAnimation(Motion.fade) { shown = true }
            }
    }
}

extension View {
    func entrance(_ key: String, index: Int = 0) -> some View { modifier(Entrance(key: key, index: index)) }
    func pageRise() -> some View { modifier(PageRise()) }
    func fadeOnChange(of value: some Equatable) -> some View { modifier(FadeOnChange(value: value)) }
}
