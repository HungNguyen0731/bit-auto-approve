import SwiftUI

/// The system at a glance: what it is doing, what needs a person, what just ran and how fast.
extension AppView {
    var overviewPage: some View {
        let items = attentionItems
        let running = model.runs.filter { $0.status == "RUNNING" || $0.status == "LEASED" }
        return GeometryReader { proxy in
            let inner = min(proxy.size.width - Space.xl * 2, 1320)
            let split = inner >= 860
            PageBody(spacing: Space.l) {
                hero(report(problems: items.count, running: running.count), problem: items.first, width: inner)
                if !model.runs.isEmpty { keyFigures(columns: inner >= 760 ? 4 : 2).entrance("overview-figures") }
                attention(Array(items.dropFirst(heroTakes(items.first, running: running.count) ? 1 : 0)))
                historyProblem
                if model.runs.isEmpty {
                    startPrompt
                } else if split {
                    HStack(alignment: .top, spacing: Space.l) {
                        activity(running).frame(maxWidth: .infinity)
                        analytics.frame(width: max(340, inner * 0.39))
                    }
                } else {
                    activity(running)
                    analytics
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    var localWorker: Worker? { model.workers.first { $0.id == model.localWorkerId } }

    var workerState: (text: String, tone: Tone) {
        if model.workers.isEmpty, model.lastRefreshAt == nil { return ("Đang kiểm tra", .info) }
        guard let localWorker else { return ("Chưa ghép với Mac này", .warning) }
        if localWorker.supportsAccountLeases != true { return ("Cần nâng cấp", .warning) }
        return localWorker.state == "ONLINE" ? ("Đang chạy", .success) : ("Không phản hồi", .danger)
    }

    // MARK: Live system

    private func report(problems: Int, running: Int) -> SystemReport {
        func link(_ tone: Tone) -> SystemReport.Link {
            switch tone {
            case .success: return .up
            case .info, .neutral: return .checking
            case .warning: return .degraded
            case .danger: return .down
            }
        }
        var report = SystemReport()
        report.vpn = link(vpnTone)
        report.worker = link(workerState.tone)
        report.server = !model.connectionIssue.isEmpty && !model.restoring ? .down : model.restoring ? .checking : link(connectionTone)
        report.running = running
        report.pendingPRs = model.unsuccessfulPRs.count
        report.problems = problems
        report.lastRunFailed = model.runs.first { $0.status == "COMPLETED" || $0.status == "FAILED" }?.status == "FAILED"
        report.loading = model.lastRefreshAt == nil || model.runs.isEmpty && model.historyLoading
        report.stale = !model.historyError.isEmpty || model.needsReauth || !model.runHistoryAvailable
        return report
    }

    /// The headline carries the first problem, so the list below only holds the others.
    /// A lost connection comes before a run: the run is held up by it too.
    private func heroTakes(_ problem: Attention?, running: Int) -> Bool {
        problem.map { running == 0 || $0.tone == .danger } ?? false
    }

    /// Words on the left, the work itself in the middle, the three connections on the right.
    private func hero(_ report: SystemReport, problem: Attention?, width: CGFloat) -> some View {
        let mood = report.mood
        let scene = width >= 720
        let taken = heroTakes(problem, running: report.running) ? problem : nil
        return HStack(spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.m) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(report.title).font(GPType.overview).tracking(-0.4)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(taken.map { $0.title + ". " + $0.detail } ?? report.detail)
                        .font(GPType.body).foregroundStyle(AppPalette.inkMuted)
                        .lineLimit(5).fixedSize(horizontal: false, vertical: true)
                        .help(taken?.detail ?? "")
                }
                heroAction(taken, running: report.running)
            }
            .frame(minWidth: 220, maxWidth: 330, alignment: .leading)
            .fadeOnChange(of: report.title)
            if scene {
                WorkflowScene(mood: mood).frame(maxWidth: .infinity).frame(height: 128)
            } else { Spacer(minLength: 0) }
            VStack(spacing: Space.xxs) {
                HealthRow(name: "VPN", state: vpnText, tone: vpnTone, symbol: "network.badge.shield.half.filled") { open(.settings) }
                HealthRow(name: "Worker", state: workerState.text, tone: workerState.tone, symbol: "desktopcomputer") { open(.settings) }
                HealthRow(name: "Server", state: connectionText, tone: connectionTone, symbol: "cloud") { open(.settings) }
            }
            .frame(width: 236)
        }
        .padding(.horizontal, Space.xl).padding(.vertical, Space.l + 4)
        .frame(minHeight: 176)
        .background {
            // The state tints the corner; the text stays on the plain surface.
            RadialGradient(colors: [mood.tone.vivid.opacity(0.13), .clear], center: UnitPoint(x: 0.62, y: 0),
                           startRadius: 0, endRadius: 520)
                .clipShape(RoundedRectangle(cornerRadius: Radius.band, style: .continuous))
                .animation(Motion.fade, value: mood)
        }
        .insetSurface(Radius.band)
    }

    @ViewBuilder private func heroAction(_ problem: Attention?, running: Int) -> some View {
        if let problem {
            Button(problem.button, action: problem.action).buttonStyle(.primaryAction)
        } else if running > 0 {
            Button { openRun(nil) } label: { Label("Theo dõi lượt chạy", systemImage: "waveform.path.ecg") }.buttonStyle(.primaryAction)
        } else {
            Button { open(.jobs) } label: { Label("Xem job tự động", systemImage: "bolt") }.buttonStyle(.quiet)
        }
    }

    // MARK: Figures

    private func keyFigures(columns: Int) -> some View {
        let done = model.runs.filter { $0.status == "COMPLETED" || $0.status == "FAILED" }
        let real = done.filter { $0.dryRun != true }.compactMap(\.result)
        let succeeded = done.filter { $0.status == "COMPLETED" }.count
        // Never rounds up to 100% while something failed.
        let rate = done.isEmpty ? 0 : succeeded == done.count ? 100 : min(99, Int((Double(succeeded) * 100 / Double(done.count)).rounded()))
        let over = "\(real.count) lượt thật gần đây"
        // Oldest first, one point per real run.
        let approved = real.reversed().map { Double($0.approved) }, merged = real.reversed().map { Double($0.merged ?? 0) }
        let cells = [
            FigureCell(symbol: "checkmark.seal", tint: Brand.emerald, label: "PR đã duyệt", value: "\(real.reduce(0) { $0 + $1.approved })",
                       note: over, history: approved) { open(.runs) },
            FigureCell(symbol: "arrow.triangle.merge", tint: Brand.purple, label: "PR đã merge", value: "\(real.reduce(0) { $0 + ($1.merged ?? 0) })",
                       note: over, history: merged) { open(.runs) },
            FigureCell(symbol: "gauge.with.dots.needle.67percent", tint: Brand.electric, label: "Tỷ lệ thành công",
                       value: done.isEmpty ? "–" : "\(rate)", unit: done.isEmpty ? "" : "%", note: "\(succeeded) trên \(done.count) lượt",
                       ring: done.isEmpty ? nil : Double(succeeded) / Double(done.count)) { open(.runs) },
            FigureCell(symbol: "square.stack.3d.up", tint: Brand.amber, label: "Hàng đợi", value: "\(model.queueItems.count)", unit: "nhánh",
                       note: queueNote) { open(.queue) }
        ]
        return Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(0..<(cells.count / columns), id: \.self) { row in
                GridRow {
                    ForEach(0..<columns, id: \.self) { column in
                        cells[row * columns + column]
                            .overlay(alignment: .leading) {
                                if column > 0 { Rectangle().fill(AppPalette.hairline).frame(width: 1).padding(.vertical, Space.l) }
                            }
                    }
                }
            }
        }
        .padding(Space.xs)
        .insetSurface()
    }

    private var queueNote: String {
        switch model.queueState {
        case .running: return model.queueProblem.isEmpty ? "Đang tự chạy" : "Đang thử lại"
        case .paused: return "Đang tạm dừng"
        case .needsLogin: return "Cần đăng nhập Bitbucket"
        case .waiting: return "Đợi kết nối server"
        }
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
        if workerState.tone != .success, workerState.tone != .info {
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

    @ViewBuilder private func attention(_ items: [Attention]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { RowDivider(inset: 32) }
                    AttentionRow(symbol: item.symbol, tone: item.tone, title: item.title, detail: item.detail,
                                 button: item.button, action: item.action)
                        .entrance("overview-attention", index: index)
                }
            }
            .padding(.horizontal, Space.l).padding(.vertical, Space.xs)
            .insetSurface()
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Cần xử lý")
        }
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
                       message: "Tạo job ở chế độ Dry Run rồi bấm Chạy ngay để thử kết nối trước khi duyệt thật.",
                       art: .approval) {
                Button("Tạo job") { newJob() }.buttonStyle(.primaryAction)
            }
        }
    }

    // MARK: Activity

    private func activity(_ running: [WorkerRun]) -> some View {
        let ended = Array(model.runs.filter { run in !running.contains { $0.id == run.id } }.prefix(8))
        let worker = model.workers.first { $0.id == model.selectedWorkerId }
        return SectionGroup("Hoạt động", detail: worker.map { "Trên \($0.name)" }) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(running) { run in
                    RunningJobRow(run: run) { openRun(run.id) }
                        .padding(.bottom, Space.s)
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
                ForEach(Array(ended.enumerated()), id: \.element.id) { index, run in
                    ActivityRunRow(run: run, last: index == ended.count - 1) { openRun(run.id) }
                        .entrance("overview-runs", index: index)
                }
            }
            .padding(Space.s)
            .insetSurface()
            .animation(Motion.expand, value: running.map(\.id))
        } trailing: {
            Button("Xem tất cả") { open(.runs) }
        }
    }

    private var analytics: some View {
        SectionGroup("Hiệu suất", detail: "Thời gian mỗi lượt chạy, mục tiêu 30 giây") {
            RunDurationChart(runs: model.runs, height: 212) { openRun($0.id) }.equatable()
                .frame(maxWidth: .infinity, alignment: .leading)
                .insetSurface()
        }
        .entrance("overview-side", index: 1)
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

/// One connection: what it is, how it is, and the way to its settings.
private struct HealthRow: View {
    let name: String
    let state: String
    let tone: Tone
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(AppPalette.inkMuted)
                    .frame(width: 20).accessibilityHidden(true)
                Text(name).font(GPType.row)
                Spacer(minLength: Space.s)
                Text(state).font(GPType.meta).foregroundStyle(tone == .success ? AppPalette.inkMuted : tone.color).lineLimit(1)
                Image(systemName: tone.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(tone.color)
                    .contentTransition(.symbolEffect(.replace)).accessibilityHidden(true)
            }
            .padding(.horizontal, 10).frame(height: 38)
        }
        .buttonStyle(RowButtonStyle())
        .help("\(name): \(state). Mở Cài đặt")
        .accessibilityElement(children: .combine)
    }
}

/// One figure of the strip. The line behind it is the real result of each run, or absent.
private struct FigureCell: View {
    let symbol: String
    let tint: Color
    let label: String
    let value: String
    var unit = "PR"
    let note: String
    var history: [Double] = []
    var ring: Double?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: 6) {
                    Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint).accessibilityHidden(true)
                    Text(label).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).lineLimit(1)
                }
                // The drawing shares the line of the number, so the note keeps the full width.
                HStack(spacing: Space.s) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        Text(value).font(GPType.metric).monospacedDigit().contentTransition(.numericText())
                        if !unit.isEmpty { Text(unit).font(GPType.meta).foregroundStyle(AppPalette.inkMuted) }
                    }
                    .fixedSize()
                    Spacer(minLength: 0)
                    if let ring { RateRing(value: ring, tint: tint).frame(width: 32, height: 32) }
                    if Sparkline.worthDrawing(history) { Sparkline(values: history, tint: tint).frame(maxWidth: 84).frame(height: 28) }
                }
                .frame(height: 34)
                Text(note).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(Motion.number, value: value)
            .padding(.horizontal, Space.l).padding(.vertical, Space.m)
        }
        .buttonStyle(RowButtonStyle(radius: Radius.card - 4))
        .help("\(label): \(note)")
    }
}

private struct RateRing: View {
    let value: Double
    let tint: Color

    var body: some View {
        ZStack {
            Circle().stroke(AppPalette.hairline, lineWidth: 4)
            Circle().trim(from: 0, to: value).stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .padding(2)
        .animation(Motion.progress, value: value)
        .accessibilityHidden(true)
    }
}

/// Work in progress. The server gives no percentage, so the bar only says that it moves.
private struct RunningJobRow: View {
    let run: WorkerRun
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(spacing: Space.m) {
                    IconTile(symbol: "bolt.fill", size: 34)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(run.jobName).font(GPType.row).lineLimit(1)
                        Text(run.status == "LEASED" ? "Worker đã nhận, đang chuẩn bị" : run.dryRun == true ? "Đang chạy thử" : "Đang quét và duyệt PR")
                            .font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
                    }
                    Spacer(minLength: Space.s)
                    if let start = (run.startedAt ?? run.createdAt).nonEmpty.flatMap(parsedDate) {
                        TimelineView(.periodic(from: start, by: 1)) { timeline in
                            Text(elapsed(from: start, to: timeline.date)).font(GPType.section).monospacedDigit()
                        }
                        .help("Thời gian đã chạy")
                    }
                }
                ActivityBar().frame(maxWidth: 320).frame(height: 4).padding(.leading, 34 + Space.m)
            }
            .padding(Space.m)
            .background(AppPalette.selected, in: RoundedRectangle(cornerRadius: Radius.selection, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Mở chi tiết lượt chạy")
    }

    private func elapsed(from start: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        return seconds < 3600 ? String(format: "%d:%02d", seconds / 60, seconds % 60)
            : String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }
}

private extension String { var nonEmpty: String? { isEmpty ? nil : self } }

/// Indeterminate progress for work whose length is unknown.
struct ActivityBar: View {
    var body: some View {
        Ambient(active: true, period: 1.8) { phase in
            Canvas { context, size in
                let shape = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2)
                context.fill(shape, with: .color(AppPalette.controlEdge))
                context.clip(to: shape)
                let width = size.width * 0.36
                let rect = CGRect(x: (size.width + width) * phase - width, y: 0, width: width, height: size.height)
                context.fill(Path(roundedRect: rect, cornerRadius: size.height / 2),
                             with: .linearGradient(Gradient(colors: [Brand.electric.opacity(0.4), Brand.primary]),
                                                   startPoint: CGPoint(x: rect.minX, y: 0), endPoint: CGPoint(x: rect.maxX, y: 0)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A finished run as one commit on the line. Only what happened is said; zeros are left out.
private struct ActivityRunRow: View {
    let run: WorkerRun
    let last: Bool
    let open: () -> Void
    @State private var expanded = false
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            ToneTile(symbol: runSymbol(run.status), tone: runTone(run.status), size: 18).padding(.top, 9)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(alignment: .top) {
                    if !last { Capsule().fill(AppPalette.hairline).frame(width: 2).padding(.top, 31).padding(.bottom, -7) }
                }
                .frame(width: 20)
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(spacing: Space.m) {
                    Text(run.jobName).font(GPType.row).lineLimit(1)
                    outcome
                    Spacer(minLength: 0)
                    Text(relativeDate(run.completedAt ?? run.createdAt)).font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
                        .monospacedDigit().fixedSize().help(displayDate(run.completedAt ?? run.createdAt))
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(AppPalette.inkMuted)
                        .rotationEffect(.degrees(expanded ? 90 : 0)).accessibilityHidden(true)
                }
                .frame(height: 36)
                if expanded { details.padding(.bottom, Space.m).transition(.opacity) }
            }
        }
        .padding(.horizontal, Space.s)
        .fixedSize(horizontal: false, vertical: true)
        .background(hovering ? AppPalette.subtleFill : .clear, in: RoundedRectangle(cornerRadius: Radius.selection, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(Motion.expand) { expanded.toggle() } }
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .focusable()
        .onKeyPress(keys: [.return, .space]) { _ in withAnimation(Motion.expand) { expanded.toggle() }; return .handled }
        .contextMenu { Button("Xem chi tiết", action: open) }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: expanded ? "Thu gọn" : "Mở rộng") { expanded.toggle() }
    }

    private var facts: [(String, Tone)] {
        guard let result = run.result else { return [] }
        var facts: [(String, Tone)] = []
        if run.dryRun == true {
            let would = result.wouldApprove ?? result.approved
            if would > 0 { facts.append(("\(would) PR sẽ duyệt", .info)) }
        } else {
            if result.approved > 0 { facts.append(("\(result.approved) đã duyệt", .success)) }
            if let merged = result.merged, merged > 0 { facts.append(("\(merged) đã merge", .success)) }
        }
        if result.failed > 0 { facts.append(("\(result.failed) lỗi", .danger)) }
        return facts
    }

    private var outcome: some View {
        HStack(spacing: Space.s) {
            if run.dryRun == true { Text("Dry Run").foregroundStyle(AppPalette.amber) }
            if facts.isEmpty {
                Text(run.status == "FAILED" ? run.result?.failureReason ?? "Thất bại"
                     : run.result == nil ? runLabel(run.status) : "Không có PR mới").foregroundStyle(AppPalette.inkMuted)
            } else {
                ForEach(facts, id: \.0) { fact in Text(fact.0).foregroundStyle(fact.1.color) }
            }
        }
        .font(GPType.meta).lineLimit(1)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let result = run.result {
                Text("Quét \(result.pullRequestsScanned) PR trong \(result.repositoriesScanned) repository · Phù hợp \(result.matched) · Đã duyệt từ trước \(result.alreadyApproved) · Bỏ qua \(result.skipped)")
                    .monospacedDigit()
                if let reason = result.failureReason { Text(reason).foregroundStyle(AppPalette.red).textSelection(.enabled) }
            } else { Text("Chưa có kết quả") }
            Button("Xem chi tiết", action: open).controlSize(.small)
        }
        .font(GPType.meta).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
    }
}
