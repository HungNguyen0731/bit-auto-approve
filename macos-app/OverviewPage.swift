import Charts
import SwiftUI

/// Three questions: what needs me, is everything connected, what just ran.
extension AppView {
    var overviewPage: some View {
        let items = attentionItems
        return GeometryReader { proxy in
            let wide = proxy.size.width >= wideDetail
            PageBody {
                band(items.count, wide: wide)
                if model.runs.isEmpty {
                    VStack(alignment: .leading, spacing: Space.page) {
                        attention(items)
                        historyProblem
                        startPrompt
                    }
                } else {
                    let inner = min(proxy.size.width - Space.page * 2, 1200)
                    let gap = wide ? Space.xl : Space.page
                    let side = min(476, (inner - gap) * (wide ? 0.40 : 0.43))
                    HStack(alignment: .top, spacing: gap) {
                        VStack(alignment: .leading, spacing: Space.page) {
                            attention(items)
                            historyProblem
                            recentRuns
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(spacing: 0) {
                            results
                            RunDurationChart(runs: model.runs, height: wide ? 220 : 176) { openRun($0.id) }.equatable()
                        }
                        .insetSurface()
                        .frame(width: side)
                        .entrance("overview-side", index: 1)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    private var localWorker: Worker? { model.workers.first { $0.id == model.localWorkerId } }

    private var workerState: (text: String, tone: Tone) {
        guard let localWorker else { return ("Chưa ghép với Mac này", .warning) }
        if localWorker.supportsAccountLeases != true { return ("Cần nâng cấp", .warning) }
        return localWorker.state == "ONLINE" ? ("Đang chạy", .success) : ("Không phản hồi", .danger)
    }

    // MARK: Band

    private func band(_ problems: Int, wide: Bool) -> some View {
        let running = model.runs.filter { $0.status == "RUNNING" || $0.status == "LEASED" }.count
        let loading = model.lastRefreshAt == nil || model.runs.isEmpty && model.historyLoading
        let incomplete = !model.connectionIssue.isEmpty || !model.historyError.isEmpty || model.needsReauth
        return ConnectionBand(
            title: problems > 0 ? "Có \(problems) việc cần xử lý" : loading ? "Đang cập nhật"
                : incomplete ? "Dữ liệu chưa đầy đủ" : "Không có việc cần xử lý",
            detail: running > 0 ? "\(running) lượt đang chạy" : loading ? "Đang tải lịch sử chạy"
                : incomplete || !model.runHistoryAvailable ? "Lịch sử chạy có thể chưa mới nhất" : "Không có lượt đang chạy",
            wide: wide
        ) {
            HStack(spacing: Space.xs) {
                bandButton("VPN", vpnText, vpnTone, "network.badge.shield.half.filled").entrance("overview-band", index: 0)
                bandButton("Worker", workerState.text, workerState.tone, "desktopcomputer").entrance("overview-band", index: 1)
                bandButton("Server", connectionText, connectionTone, "cloud").entrance("overview-band", index: 2)
            }
        }
    }

    private func bandButton(_ name: String, _ value: String, _ tone: Tone, _ symbol: String) -> some View {
        BandButton(label: name, symbol: symbol, state: value, tone: tone, help: "\(name): \(value). Mở Cài đặt") { open(.settings) }
    }

    // MARK: Results

    private var results: some View {
        let done = model.runs.filter { $0.status == "COMPLETED" || $0.status == "FAILED" }
        let real = done.filter { $0.dryRun != true }.compactMap(\.result)
        let succeeded = done.filter { $0.status == "COMPLETED" }.count
        // Never rounds up to 100% while something failed.
        let rate = done.isEmpty ? 0 : succeeded == done.count ? 100 : min(99, Int((Double(succeeded) * 100 / Double(done.count)).rounded()))
        return Grid(horizontalSpacing: Space.xs, verticalSpacing: Space.xs) {
            GridRow {
                statButton(.runs, "Đã duyệt", "\(real.reduce(0) { $0 + $1.approved })", "PR", "\(done.count) lượt, trừ Dry Run")
                statButton(.runs, "Đã merge", "\(real.reduce(0) { $0 + ($1.merged ?? 0) })", "PR", "\(done.count) lượt, trừ Dry Run")
            }
            GridRow {
                statButton(.runs, "Chạy thành công", done.isEmpty ? "–" : "\(rate)", done.isEmpty ? "" : "%",
                           "\(succeeded) trên \(done.count) lượt")
                statButton(.queue, "Hàng đợi", "\(model.queueItems.count)", "nhánh",
                           queueNote)
            }
        }
        .padding(Space.s)
    }

    private var queueNote: String {
        switch model.queueState {
        case .running: return model.queueProblem.isEmpty ? "Đang tự chạy" : "Đang thử lại"
        case .paused: return "Đang tạm dừng"
        case .needsLogin: return "Cần đăng nhập Bitbucket"
        case .waiting: return "Đợi kết nối server"
        }
    }

    private func statButton(_ target: AppPage, _ label: String, _ value: String, _ unit: String, _ note: String) -> some View {
        Button { open(target) } label: {
            Metric(label: label, value: value, unit: unit, note: note).padding(.horizontal, 10).padding(.vertical, 9)
        }
        .buttonStyle(RowButtonStyle())
        .help("\(label): \(note). Mở \(target.title)")
    }

    // MARK: Attention

    private struct Attention: Identifiable {
        let id: String, symbol: String, tone: Tone, title: String, detail: String, button: String
        let action: () -> Void
    }

    private var attentionItems: [Attention] {
        var items: [Attention] = []
        if model.vpnStatus == .disconnected {
            items.append(Attention(id: "vpn", symbol: "network.slash", tone: .danger, title: "Mất kết nối VPN",
                                   detail: "Job tạm chờ cho tới khi VPN trở lại.", button: "Kết nối lại") {
                Task { await model.manualReconnectVpn() }
            })
        }
        if workerState.tone != .success {
            items.append(Attention(id: "worker", symbol: "desktopcomputer", tone: workerState.tone,
                                   title: "Worker – " + workerState.text,
                                   detail: "Job tự động duyệt chỉ chạy khi Worker hoạt động.", button: "Mở Cài đặt") { open(.settings) })
        }
        let prError = model.prsError.isEmpty ? model.prRegistryError : model.prsError
        // Without the VPN every Bitbucket call fails; the line above already says why.
        if !prError.isEmpty, model.vpnStatus != .disconnected {
            items.append(Attention(id: "pr-error", symbol: "arrow.triangle.pull", tone: .warning, title: "Chưa đọc được PR từ Bitbucket",
                                   detail: prError, button: "Đăng nhập lại Bitbucket") {
                loginRequest = BitbucketLoginRequest(forPipeline: true)
            })
        }
        if model.queueState == .needsLogin, prError.isEmpty {
            items.append(Attention(id: "queue-login", symbol: "key", tone: .warning, title: "Hàng đợi triển khai cần đăng nhập Bitbucket",
                                   detail: "Đăng nhập xong hàng đợi tự chạy tiếp.", button: "Đăng nhập lại Bitbucket") {
                loginRequest = BitbucketLoginRequest(forPipeline: true)
            })
        }
        if !model.unsuccessfulPRs.isEmpty {
            items.append(Attention(id: "prs", symbol: "arrow.triangle.pull", tone: .warning,
                                   title: "\(model.unsuccessfulPRs.count) PR chưa xong",
                                   detail: "Có build lỗi, đang dừng hoặc đang chờ.", button: "Xem PR") { open(.unfinishedPRs) })
        }
        if let run = model.runs.first(where: { $0.status == "COMPLETED" || $0.status == "FAILED" }), run.status == "FAILED" {
            items.append(Attention(id: "run", symbol: "xmark.circle", tone: .danger, title: "Lượt chạy gần nhất thất bại: \(run.jobName)",
                                   detail: run.result?.failureReason ?? relativeDate(run.createdAt), button: "Xem lý do") {
                openRun(run.id)
            })
        }
        return items
    }

    private func attention(_ items: [Attention]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { RowDivider(inset: 32) }
                AttentionRow(symbol: item.symbol, tone: item.tone, title: item.title, detail: item.detail,
                             button: item.button, action: item.action)
                    .entrance("overview-attention", index: index)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Cần xử lý")
    }

    @ViewBuilder private var historyProblem: some View {
        if !model.runHistoryAvailable {
            InlineNotice(tone: .warning, title: "Server chưa có API lịch sử chạy", message: "Cần deploy backend mới.")
        }
        if !model.historyError.isEmpty {
            InlineNotice(tone: .danger, title: "Không tải được lịch sử", message: model.historyError) {
                Button("Thử lại") { Task { await model.refreshHistory() } }.disabled(model.historyLoading)
            }
        }
    }

    /// Without history there is nothing to chart, so the page offers the first step instead.
    @ViewBuilder private var startPrompt: some View {
        if model.historyLoading || model.busy {
            SectionGroup("Đang tải lịch sử chạy") { ForEach(0..<4, id: \.self) { _ in SkeletonRow() } }
        } else {
            EmptyState(symbol: "clock.arrow.circlepath", title: "Chưa có lượt chạy",
                       message: "Tạo job ở chế độ Dry Run rồi bấm Chạy ngay để thử kết nối trước khi duyệt thật.") {
                Button("Tạo job") { newJob() }.buttonStyle(.primaryAction)
            }
        }
    }

    private var recentRuns: some View {
        let runs = Array(model.runs.prefix(8))
        let worker = model.workers.first { $0.id == model.selectedWorkerId }
        return SectionGroup("Vừa chạy", detail: worker.map { "Trên \($0.name)" }) {
            ForEach(Array(runs.enumerated()), id: \.element.id) { index, run in
                Button { openRun(run.id) } label: {
                    RecentRunRow(run: run, summary: approvalSummary(run), first: index == 0, last: index == runs.count - 1)
                }
                .buttonStyle(RowButtonStyle())
                // The highlight reaches past the text; the text keeps the page margin.
                .padding(.horizontal, -Space.s)
                .entrance("overview-runs", index: index)
            }
        } trailing: {
            Button("Xem tất cả") { open(.runs) }
        }
    }

    // MARK: VPN wording, shared with Settings

    var vpnTone: Tone {
        switch model.vpnStatus {
        case .connected: return .success
        case .reconnecting: return .warning
        case .disconnected: return .danger
        case .checking: return .info
        }
    }

    var vpnText: String {
        switch model.vpnStatus {
        case .connected: return "Đã kết nối"
        case .reconnecting: return "Đang kết nối lại"
        case .disconnected: return "Mất kết nối"
        case .checking: return "Đang kiểm tra"
        }
    }
}

/// One thing to fix: what, why, and the button that fixes it. Long technical text unfolds.
private struct AttentionRow: View {
    let symbol: String
    let tone: Tone
    let title: String
    let detail: String
    let button: String
    let action: () -> Void
    @State private var expanded = false

    private var long: Bool { detail.count > 140 }

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            ToneTile(symbol: symbol, tone: tone).padding(.top, 1)
            FitLine(minLeading: 200) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(title).font(GPType.row).fixedSize(horizontal: false, vertical: true)
                    Text(detail).font(GPType.body).foregroundStyle(AppPalette.inkMuted)
                        .lineLimit(long && !expanded ? 2 : nil).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: Space.s) {
                    Button(button, action: action)
                    if long {
                        Button(expanded ? "Thu gọn" : "Chi tiết") { expanded.toggle() }
                            .accessibilityHint("Hiện toàn bộ thông báo")
                    }
                }
                .controlSize(.small)
            }
        }
        .padding(.vertical, Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A run as one commit on the line that joins the list.
private struct RecentRunRow: View {
    let run: WorkerRun
    let summary: String
    let first: Bool
    let last: Bool

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            VStack(spacing: Space.xs) {
                line.opacity(first ? 0 : 1).frame(height: 6)
                ToneTile(symbol: runSymbol(run.status), tone: runTone(run.status))
                line.opacity(last ? 0 : 1)
            }
            .frame(width: 20)
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Text(run.jobName).font(GPType.row).lineLimit(1)
                    Spacer(minLength: Space.s)
                    Text(relativeDate(run.createdAt)).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).monospacedDigit()
                        .fixedSize().help(displayDate(run.createdAt))
                }
                Text("\(runLabel(run.status)) · \(summary)").font(GPType.body).foregroundStyle(AppPalette.inkMuted)
                    .lineLimit(1).help("\(runLabel(run.status)) · \(summary)")
            }
            .padding(.vertical, 10)
        }
        .padding(.horizontal, Space.s)
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
    }

    private var line: some View { Capsule().fill(AppPalette.stroke).frame(width: 2) }
}

/// How long each of the latest runs took, against the 30-second goal.
/// Drawing it is costly, so it is compared by its runs and left alone when they are the same.
private struct RunDurationChart: View, @MainActor Equatable {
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
            Hairline().padding(.horizontal, Space.l)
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
            .padding(.horizontal, 18).padding(.vertical, Space.l)
            .onAppear {
                guard !grown else { return }
                Played.markLater("chart")
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.5).delay(0.12)) { grown = true }
            }
        }
    }

    /// Reserved lines, so pointing at a bar never covers or moves the chart.
    private func readout(_ bars: [Bar]) -> some View {
        let bar = hovered.flatMap { bars.indices.contains($0) ? bars[$0] : nil } ?? bars[bars.count - 1]
        let note = "\(hovered == nil ? "Mới nhất" : runLabel(bar.run.status)) · \(clockTime(bar.end)) · \(bar.run.jobName)"
        return VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("Thời gian mỗi lượt chạy").font(GPType.meta).foregroundStyle(AppPalette.inkMuted).accessibilityAddTraits(.isHeader)
                Spacer(minLength: Space.s)
                Text("\(Int(bar.seconds.rounded()))").font(GPType.metric).monospacedDigit()
                Text("giây").font(GPType.body).foregroundStyle(AppPalette.inkMuted)
            }
            Text(note).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).lineLimit(1).help(note)
        }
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
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2))
                    .annotation(position: .top, spacing: 2) {
                        if bar.failed, grown { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(AppPalette.chartBad) }
                    }
            }
            if let hovered {
                RectangleMark(xStart: .value("Lượt", Double(hovered) - 0.42), xEnd: .value("Lượt", Double(hovered) + 0.42),
                              yStart: .value("Giây", 0.0), yEnd: .value("Giây", top * 0.02))
                    .foregroundStyle(AppPalette.ink)
            }
            RuleMark(y: .value("Mục tiêu", Self.goal))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4])).foregroundStyle(AppPalette.inkFaint)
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
