import Charts
import SwiftUI

/// How long each of the latest runs took, against the 30-second goal.
/// Drawing it is costly, so it is compared by its runs and left alone when they are the same.
struct RunDurationChart: View, @MainActor Equatable {
    let runs: [WorkerRun]
    let height: CGFloat
    let open: (WorkerRun) -> Void

    static func == (a: Self, b: Self) -> Bool { a.height == b.height && a.runs == b.runs }

    var body: some View { RunDurationBars(bars: RunDurationBars.make(runs), height: height, open: open) }
}

private struct RunDurationBars: View {
    let bars: [Bar]
    let height: CGFloat
    let open: (WorkerRun) -> Void
    @State private var hovered: Int?
    /// The bars grow from the axis once per session.
    @State private var grown = Played.has("chart")
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let limit = 30, goal = 30.0

    struct Bar: Identifiable {
        let id: Int, run: WorkerRun, seconds: Double, end: Date
        var failed: Bool { run.status == "FAILED" }
    }

    static func make(_ runs: [WorkerRun]) -> [Bar] {
        var latest: [(WorkerRun, Double, Date)] = []
        for run in runs where run.status == "COMPLETED" || run.status == "FAILED" {
            guard let start = run.startedAt.flatMap(parsedDate), let end = run.completedAt.flatMap(parsedDate) else { continue }
            latest.append((run, max(0, end.timeIntervalSince(start)), end))
            if latest.count == limit { break }
        }
        return latest.reversed().enumerated().map { Bar(id: $0.offset, run: $0.element.0, seconds: $0.element.1, end: $0.element.2) }
    }

    var body: some View {
        if bars.count > 1 {
            let slow = bars.filter { $0.seconds > Self.goal }.count
            VStack(alignment: .leading, spacing: Space.m) {
                readout(bars)
                chart(bars)
                FitLine(spacing: Space.s, lineSpacing: 6) {
                    Text(slow == 0 ? "\(bars.count) lượt gần nhất đều trong 30 giây"
                         : "\(slow) trên \(bars.count) lượt lâu hơn 30 giây")
                        .font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
                    HStack(spacing: Space.m) {
                        legend("Hoàn tất", AppPalette.chartGood, "square.fill")
                        legend("Thất bại", AppPalette.chartBad, "xmark.square.fill")
                    }
                }
            }
            .padding(Space.l)
            .onAppear {
                guard !grown else { return }
                Played.markLater("chart")
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.5).delay(0.12)) { grown = true }
            }
        }
    }

    /// Three real numbers over the drawn runs.
    private func readout(_ bars: [Bar]) -> some View {
        let last = bars[bars.count - 1]
        let average = bars.map(\.seconds).reduce(0, +) / Double(bars.count)
        let good = bars.filter { !$0.failed }.count
        // Never rounds up to 100% while something failed.
        let rate = good == bars.count ? 100 : min(99, Int((Double(good) * 100 / Double(bars.count)).rounded()))
        return HStack(alignment: .top, spacing: Space.l) {
            figure("Mới nhất", "\(Int(last.seconds.rounded()))", "giây")
            figure("Trung bình", "\(Int(average.rounded()))", "giây")
            figure("Thành công", "\(rate)", "%")
        }
    }

    private func figure(_ label: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(label).font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(size: 20, weight: .semibold)).monospacedDigit()
                Text(unit).font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func tooltip(_ bar: Bar) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(spacing: Space.s) {
                Text("\(Int(bar.seconds.rounded())) giây").font(GPType.control).monospacedDigit()
                StateLabel(runLabel(bar.run.status), tone: runTone(bar.run.status))
            }
            Text(bar.run.jobName).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).lineLimit(1)
            Text(displayDate(bar.run.completedAt ?? bar.run.createdAt)).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).monospacedDigit()
        }
        .padding(.horizontal, 10).padding(.vertical, Space.s)
        .frame(maxWidth: 220, alignment: .leading).fixedSize()
        .background(AppPalette.raised, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(AppPalette.controlEdge))
        .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
    }

    private func legend(_ text: String, _ color: Color, _ symbol: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).imageScale(.small).foregroundStyle(color).accessibilityHidden(true)
            Text(text).foregroundStyle(AppPalette.inkMuted)
        }
        .font(GPType.meta)
        .fixedSize()
    }

    private func chart(_ bars: [Bar]) -> some View {
        let top = max(45, (bars.map(\.seconds).max() ?? 0) * 1.15)
        // Steps of whole half minutes, at most three above zero, and always the goal when it has room.
        let step = max(1, (top / Self.goal / 3).rounded(.up)) * Self.goal
        let steps = Array(stride(from: 0, through: top, by: step))
        let ticks = step > Self.goal && Self.goal / top * height > 16 ? [0, Self.goal] + steps.dropFirst() : steps
        return Chart {
            ForEach(bars) { bar in
                // Explicit edges: a ratio width collapses to nothing on a continuous axis.
                RectangleMark(xStart: .value("Lượt", Double(bar.id) - 0.31), xEnd: .value("Lượt", Double(bar.id) + 0.31),
                              yStart: .value("Giây", 0.0), yEnd: .value("Giây", grown ? bar.seconds : 0))
                    .foregroundStyle(bar.failed ? AppPalette.chartBad : AppPalette.chartGood)
                    .opacity(hovered == nil || hovered == bar.id ? 1 : 0.35)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3))
                    .annotation(position: .top, spacing: 2) {
                        if bar.failed, grown { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(AppPalette.chartBad) }
                    }
            }
            if let hovered, bars.indices.contains(hovered) {
                RuleMark(x: .value("Lượt", Double(hovered)))
                    .lineStyle(StrokeStyle(lineWidth: 1)).foregroundStyle(AppPalette.controlEdge).zIndex(-1)
                    .annotation(position: .top, spacing: 0, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        tooltip(bars[hovered])
                    }
            }
            RuleMark(y: .value("Mục tiêu", Self.goal))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4])).foregroundStyle(AppPalette.stroke)
        }
        .chartXScale(domain: -0.5...(Double(bars.count) - 0.5))
        .chartYScale(domain: 0...top)
        .chartXAxis {
            AxisMarks(values: [0, bars.count / 2, bars.count - 1]) { value in
                if let index = value.as(Int.self), bars.indices.contains(index) {
                    AxisValueLabel(anchor: index == 0 ? .topLeading : index == bars.count - 1 ? .topTrailing : .top) {
                        Text(clockTime(bars[index].end)).monospacedDigit()
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: ticks) { value in
                if value.as(Double.self) != Self.goal { AxisGridLine().foregroundStyle(AppPalette.hairline) }
                AxisValueLabel { if let seconds = value.as(Double.self) { Text("\(Int(seconds))s").monospacedDigit() } }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        guard case .active(let point) = phase, let frame = proxy.plotFrame else { if hovered != nil { hovered = nil }; return }
                        let next = index(at: point.x - geometry[frame].minX, proxy, bars.count)
                        if next != hovered { hovered = next }
                    }
                    .onTapGesture { if let hovered, bars.indices.contains(hovered) { open(bars[hovered].run) } }
            }
        }
        .frame(height: height)
        .help("Bấm một cột để mở lượt chạy")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Biểu đồ thời gian \(bars.count) lượt chạy gần nhất, mục tiêu 30 giây")
        .accessibilityChildren {
            ForEach(bars) { bar in
                Button("\(bar.run.jobName), \(clockTime(bar.end)), \(Int(bar.seconds.rounded())) giây, \(runLabel(bar.run.status))") {
                    open(bar.run)
                }
            }
        }
    }

    private func index(at x: CGFloat, _ proxy: ChartProxy, _ count: Int) -> Int? {
        guard let value: Double = proxy.value(atX: x) else { return nil }
        let index = Int(value.rounded())
        return (0..<count).contains(index) ? index : nil
    }
}
