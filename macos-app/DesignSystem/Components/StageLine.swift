import SwiftUI

/// One stop of a process, with the state it is really in.
struct Stage: Identifiable {
    enum State { case idle, next, active, done, blocked, failed }
    let id: String
    let symbol: String
    let title: String
    let detail: String
    let state: State

    fileprivate var tone: Tone {
        switch state {
        case .idle: return .neutral
        case .next, .active: return .info
        case .done: return .success
        case .blocked: return .warning
        case .failed: return .danger
        }
    }
    fileprivate var badge: String? {
        switch state {
        case .done: return "checkmark"
        case .blocked: return "pause.fill"
        case .failed: return "exclamationmark"
        case .idle, .next, .active: return nil
        }
    }
    fileprivate var spoken: String {
        switch state {
        case .idle: return "chưa tới"
        case .next: return "tiếp theo"
        case .active: return "đang chạy"
        case .done: return "xong"
        case .blocked: return "đang giữ"
        case .failed: return "có lỗi"
        }
    }
}

/// Connected stops on one line. Only the stop at work moves, and only while it works.
struct StageLine: View {
    let stages: [Stage]
    private let node: CGFloat = 44

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(stages.enumerated()), id: \.element.id) { index, stage in
                VStack(spacing: 10) {
                    HStack(spacing: 0) {
                        rail(before: index)
                        StageNode(stage: stage, size: node)
                        rail(before: index + 1)
                    }
                    VStack(spacing: 3) {
                        Text(stage.title).font(GPType.row).foregroundStyle(stage.state == .idle ? AppPalette.inkMuted : AppPalette.ink)
                        Text(stage.detail).font(GPType.meta).monospacedDigit()
                            .foregroundStyle(stage.state == .failed || stage.state == .blocked ? stage.tone.color : AppPalette.inkMuted)
                            .lineLimit(3)
                    }
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Space.s)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Bước \(index + 1): \(stage.title), \(stage.spoken)")
                .accessibilityValue(stage.detail)
            }
        }
    }

    /// Half of the rail between two stops; the ends of the line have none.
    private func rail(before index: Int) -> some View {
        let joined = index > 0 && index < stages.count
        let reached = joined && stages[index - 1].state == .done
        return Capsule()
            .fill(joined ? (reached ? AppPalette.mint : AppPalette.stroke) : .clear)
            .frame(height: 3).frame(maxWidth: .infinity)
            .animation(Motion.fade, value: reached)
    }
}

private struct StageNode: View {
    let stage: Stage
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(stage.tone.wash)
            if stage.state == .active {
                Circle().stroke(stage.tone.color.opacity(0.22), lineWidth: 2.5)
                Ambient(active: true, period: 1.6) { phase in
                    Circle().trim(from: 0, to: 0.28)
                        .stroke(stage.tone.color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(phase * 360))
                }
            } else {
                Circle().stroke(stage.state == .idle ? AppPalette.stroke : stage.tone.color, lineWidth: 2)
            }
            Image(systemName: stage.symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(stage.tone.color)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            if let badge = stage.badge {
                Image(systemName: badge).font(.system(size: 8, weight: .black)).foregroundStyle(AppPalette.surface)
                    .frame(width: 17, height: 17).background(stage.tone.color, in: Circle())
                    .overlay(Circle().stroke(AppPalette.surface, lineWidth: 2))
                    .offset(x: 3, y: 3)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.horizontal, 6)
        .animation(Motion.marker, value: stage.badge)
    }
}
