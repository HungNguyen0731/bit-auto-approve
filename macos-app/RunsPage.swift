import SwiftUI

extension AppView {
    private static let runFilters = ["Tất cả", "Đang chạy", "Thành công", "Thất bại"]

    /// The run on the right: the chosen one, or the first visible one until the user clears it.
    private func effectiveRunId(_ visible: [WorkerRun]) -> String? {
        if let selectedRunId, visible.contains(where: { $0.executionId == selectedRunId }) { return selectedRunId }
        return runDeselected ? nil : visible.first?.executionId
    }

    var runsPage: some View {
        let visible = model.runs.filter { matches($0, runFilter) }
        let current = effectiveRunId(visible)
        return VStack(spacing: 0) {
            FilterBar {
                Picker("Trạng thái", selection: Binding(get: { runFilter }, set: { runFilter = $0; runDeselected = false })) {
                    ForEach(Self.runFilters, id: \.self) { name in
                        // Queued and retryable runs are in this group too, so it is not only the running ones.
                        Text("\(name == "Đang chạy" ? "Chưa xong" : name) \(model.runs.filter { matches($0, name) }.count)").tag(name)
                    }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize().monospacedDigit()
                .help("Chưa xong gồm lượt đang chờ, đang chạy và chờ kết nối")
            } tools: {
                if model.historyLoading { ProgressView().controlSize(.small).accessibilityLabel("Đang tải lịch sử") }
                let worker = model.workers.first { $0.id == model.selectedWorkerId }
                ChoiceMenu(label: "Worker", value: worker.map { "\($0.name)\($0.id == model.localWorkerId ? " (Mac này)" : "")" } ?? (model.workers.isEmpty ? "Chưa có Worker" : "Chọn Worker"),
                           selection: Binding(get: { model.selectedWorkerId }, set: { id in
                    model.selectedWorkerId = id
                    selectedRunId = nil
                    runDeselected = false
                    Task { await model.refreshHistory() }
                })) {
                    if model.workers.isEmpty { Text("Chưa có Worker").tag("") }
                    ForEach(model.workers) { Text("\($0.name)\($0.id == model.localWorkerId ? " (Mac này)" : "")").tag($0.id) }
                }
                .fixedSize()
            }
            Hairline()
            if !model.runHistoryAvailable {
                InlineNotice(tone: .warning, title: "Server chưa có API lịch sử chạy", message: "Cần deploy backend mới.")
                    .padding([.horizontal, .top], Space.page).padding(.bottom, Space.m)
            }
            if !model.historyError.isEmpty {
                InlineNotice(tone: .danger, title: "Không tải được lịch sử", message: model.historyError) {
                    Button("Thử lại") { Task { await model.refreshHistory() } }.disabled(model.historyLoading)
                }
                .padding([.horizontal, .top], Space.page).padding(.bottom, Space.m)
            }
            if visible.isEmpty {
                noRuns
            } else {
                GeometryReader { proxy in
                    HSplitView {
                        runList(visible, current: current)
                            .frame(minWidth: 320, idealWidth: proxy.size.width >= wideDetail ? 440 : 360, maxWidth: 520, maxHeight: .infinity)
                        Group {
                            if let run = visible.first(where: { $0.executionId == current }) {
                                runDetail(run, wide: proxy.size.width >= wideDetail).id(run.executionId)
                            } else {
                                EmptyState(symbol: "doc.text.magnifyingglass", title: "Chọn một lượt chạy",
                                           message: "Kết quả và từng PR sẽ hiện ở đây.")
                            }
                        }
                        .fadeOnChange(of: current)
                        .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
                        .background(AppPalette.canvas)
                    }
                }
            }
        }
    }

    @ViewBuilder private var noRuns: some View {
        if model.historyLoading {
            VStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { index in
                    if index > 0 { RowDivider(inset: 30) }
                    SkeletonRow()
                }
                Spacer()
            }
            .padding(.horizontal, Space.page)
        } else {
            VStack {
                EmptyState(symbol: "clock", title: "Không có lượt chạy",
                           message: "Chọn Worker hoặc trạng thái khác, hoặc chạy một job.",
                           art: runFilter == "Tất cả" ? .worker : .noResults) {
                    HStack {
                        if runFilter != "Tất cả" { Button("Xóa bộ lọc") { runFilter = "Tất cả" } }
                        Button("Mở Tự động duyệt") { open(.jobs) }
                    }
                }
                .padding(.top, 40)
                Spacer()
            }
        }
    }

    private func runList(_ runs: [WorkerRun], current: String?) -> some View {
        ScrollViewReader { proxy in
            List(selection: Binding(get: { current }, set: { id in
                selectedRunId = id
                runDeselected = id == nil
            })) {
                ForEach(Array(runs.enumerated()), id: \.element.id) { index, run in
                    RunRow(run: run, summary: shortSummary(run), full: fullSummary(run))
                        .entrance("runs", index: index)
                        .tag(run.executionId)
                        .listRowSeparatorTint(AppPalette.hairline)
                        .listSelection(run.executionId == current)
                }
            }
            .listStyle(.inset).scrollContentBackground(.hidden)
            .fadeOnChange(of: runFilter)
            // A run opened from another page may be far down the list.
            .onAppear { if let selectedRunId { proxy.scrollTo(selectedRunId, anchor: .center) } }
            .onChange(of: selectedRunId) { if let selectedRunId { proxy.scrollTo(selectedRunId) } }
        }
    }

    private func fullSummary(_ run: WorkerRun) -> String {
        guard let result = run.result else { return runLabel(run.status) }
        return "\(approvalSummary(run)) · Bỏ qua \(result.skipped) · Lỗi \(result.failed)"
    }

    private func shortSummary(_ run: WorkerRun) -> String {
        guard let result = run.result else { return runLabel(run.status) }
        if run.dryRun == true { return "Dự kiến \(result.wouldApprove ?? result.approved) · Đã duyệt 0" }
        return "Duyệt \(result.approved) · Merge \(result.merged ?? 0) · Bỏ qua \(result.skipped) · Lỗi \(result.failed)"
    }

    private func matches(_ run: WorkerRun, _ filter: String) -> Bool {
        switch filter {
        case "Thành công": return run.status == "COMPLETED"
        case "Thất bại": return run.status == "FAILED"
        case "Đang chạy": return !["COMPLETED", "FAILED"].contains(run.status)
        default: return true
        }
    }

    func approvalSummary(_ run: WorkerRun) -> String {
        guard let result = run.result else { return "Chưa có kết quả" }
        if run.dryRun == true { return "Đã approve thật 0 · Dự kiến \(result.wouldApprove ?? result.approved)" }
        return "Đã approve thật \(result.approved) · Đã merge \(result.merged ?? 0)"
    }

    /// Colour only when there is something to notice; a row of zeros stays quiet.
    private func runFigure(_ label: String, _ value: Int, _ tone: Tone) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text("\(value)").font(GPType.metric).monospacedDigit()
                .foregroundStyle(value == 0 ? AppPalette.inkMuted : tone == .danger ? tone.color : AppPalette.ink)
            Text(label).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func runDetail(_ run: WorkerRun, wide: Bool) -> some View {
        let details = model.logs.filter { $0.executionId == run.executionId }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.page) {
                VStack(alignment: .leading, spacing: 6) {
                    InspectorHeader(title: run.jobName) {
                        Text(run.trigger == "MANUAL" ? "Chạy thủ công" : "Lịch tự động").foregroundStyle(AppPalette.inkMuted)
                    } actions: {
                        if run.dryRun == true { StateLabel("Dry Run", tone: .warning, symbol: "eye", emphasis: true) }
                        StateLabel(runLabel(run.status), tone: runTone(run.status), symbol: runSymbol(run.status), emphasis: true)
                    }
                    if run.dryRun == true {
                        Text("Chỉ mô phỏng, chưa gửi approve lên Bitbucket.").foregroundStyle(AppPalette.inkMuted)
                    }
                }
                if let reason = run.result?.failureReason, !reason.isEmpty {
                    InlineNotice(tone: .danger, title: "Có lỗi khi chạy", message: reason)
                }
                if let result = run.result {
                    HStack(spacing: Space.l) {
                        runFigure("Khớp rule", result.matched, .info)
                        runFigure(run.dryRun == true ? "Dự kiến duyệt" : "Đã duyệt",
                                  run.dryRun == true ? result.wouldApprove ?? result.approved : result.approved, .success)
                        runFigure("Đã merge", result.merged ?? 0, .success)
                        runFigure("Lỗi", result.failed, .danger)
                    }
                    .padding(.vertical, Space.l)
                    .overlay(alignment: .top) { Hairline() }
                    .overlay(alignment: .bottom) { Hairline() }
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    InfoRow(label: "Bắt đầu", value: displayDate(run.startedAt ?? run.createdAt))
                    if let completed = run.completedAt { InfoRow(label: "Kết thúc", value: displayDate(completed)) }
                    if let result = run.result {
                        InfoRow(label: "Đã quét", value: "\(result.repositoriesScanned) repo · \(result.pullRequestsScanned) PR")
                        InfoRow(label: "Còn lại", value: "Đã duyệt từ trước \(result.alreadyApproved) · Bỏ qua \(result.skipped)")
                    }
                    DisclosureGroup("Chi tiết kỹ thuật") {
                        VStack(spacing: Space.xs) {
                            InfoRow(label: "Lượt chạy", value: run.executionId, monospaced: true)
                            InfoRow(label: "Worker", value: run.workerId, monospaced: true)
                        }
                        .padding(.top, Space.xs)
                    }
                    .foregroundStyle(AppPalette.inkMuted).padding(.top, Space.xs)
                }
                if !["COMPLETED", "FAILED"].contains(run.status) {
                    FitLine {
                        Text("Lượt chạy sẽ tự cập nhật khi Worker gửi kết quả.").foregroundStyle(AppPalette.inkMuted)
                        Button("Hủy lượt treo…", role: .destructive) { runToCancel = run }.disabled(model.busy)
                    }
                }
                SectionGroup("Pull request (\(details.count))", inset: true) {
                    if details.isEmpty {
                        Text("Không có log PR trong lượt này.").foregroundStyle(AppPalette.inkMuted).padding(Space.l)
                    }
                    ForEach(details) { item in
                        if item.id != details.first?.id { RowDivider(inset: 48) }
                        logRow(item)
                    }
                } trailing: {
                    if !details.isEmpty { CopyButton(title: "Sao chép log") { logText(run, details) } }
                }
            }
            .font(GPType.body)
            .padding(Space.page)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: wide ? .center : .leading)
        }
    }

    private func logRow(_ item: ExecutionLog) -> some View {
        let state = logState(item)
        return HStack(alignment: .top, spacing: Space.m) {
            ToneTile(symbol: state.symbol, tone: state.tone)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                    Text(item.prTitle ?? item.repository ?? "Worker").font(GPType.control).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Space.s)
                    Text(parsedDate(item.timestamp).map { clockTime($0, seconds: true) } ?? "").font(GPType.meta).monospacedDigit()
                        .foregroundStyle(AppPalette.inkMuted).fixedSize()
                }
                Text([state.text, item.prTitle == nil ? nil : item.repository].compactMap(\.self).joined(separator: " · "))
                    .foregroundStyle(state.tone == .danger ? state.tone.color : AppPalette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                if let reason = item.failureReason, !reason.isEmpty {
                    Text(reason).font(item.status == "FAILED" ? GPType.mono : GPType.body)
                        .foregroundStyle(item.status == "FAILED" ? AppPalette.ink : AppPalette.inkMuted)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        .padding(item.status == "FAILED" ? Space.s : 0)
                        .frame(maxWidth: item.status == "FAILED" ? .infinity : nil, alignment: .leading)
                        .background(item.status == "FAILED" ? AppPalette.errorWash : .clear,
                                    in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                }
            }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.m)
    }

    /// Plain text of one run, for a chat or a ticket.
    private func logText(_ run: WorkerRun, _ details: [ExecutionLog]) -> String {
        var lines = ["\(run.jobName) · \(runLabel(run.status))\(run.dryRun == true ? " · Dry Run" : "") · \(displayDate(run.createdAt))",
                     "Lượt chạy: \(run.executionId)", fullSummary(run)]
        if let reason = run.result?.failureReason, !reason.isEmpty { lines.append("Lỗi: \(reason)") }
        lines += details.map { item in
            [displayDate(item.timestamp), logState(item).text, item.repository, item.prTitle, item.failureReason]
                .compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
        }
        return lines.joined(separator: "\n")
    }

    private func logState(_ item: ExecutionLog) -> (text: String, tone: Tone, symbol: String) {
        switch item.status {
        case "DRY_RUN": return ("Dry Run, chưa approve", .warning, "eye")
        case "STARTED": return ("Bắt đầu", .info, "play.circle.fill")
        case "SCANNING_REPO": return ((item.repository ?? "").contains("/") ? "Đang quét repo" : "Đang lấy PR", .info, "magnifyingglass")
        case "APPROVED": return ("Đã duyệt", .success, "checkmark.seal.fill")
        case "MERGED": return ("Đã merge", .success, "arrow.triangle.merge")
        case "SKIPPED": return ("Bỏ qua", .neutral, "forward.fill")
        case "ALREADY_APPROVED": return ("Đã duyệt từ trước", .neutral, "checkmark.circle")
        case "FAILED": return ("Lỗi", .danger, "xmark.circle.fill")
        case "PAUSED_VPN": return ("Tạm dừng vì VPN", .warning, "pause.circle.fill")
        case "RESUMED": return ("Đã chạy tiếp", .info, "play.circle.fill")
        case "MATCHING_PR": return ("Đang so rule", .info, "line.3.horizontal.decrease.circle")
        case "CHECKING_CI": return ("Đang kiểm tra CI", .info, "arrow.triangle.2.circlepath")
        default: return (item.status, .neutral, "circle")
        }
    }
}

/// Two lines per run: which job and when, then what came of it.
private struct RunRow: View {
    let run: WorkerRun
    let summary: String
    let full: String

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            ToneTile(symbol: runSymbol(run.status), tone: runTone(run.status))
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Text(run.jobName).font(GPType.row).lineLimit(1)
                    Spacer(minLength: Space.xs)
                    Text(relativeDate(run.createdAt)).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).monospacedDigit().fixedSize()
                }
                HStack(spacing: Space.s) {
                    Text(summary).font(GPType.body).foregroundStyle(AppPalette.inkMuted).lineLimit(1)
                    Spacer(minLength: Space.xs)
                    if run.dryRun == true { StateLabel("Dry Run", tone: .warning, symbol: "eye") }
                }
            }
        }
        .padding(.vertical, 7)
        .frame(minHeight: 48)
        .help("\(displayDate(run.createdAt)) · \(run.trigger == "MANUAL" ? "Chạy thủ công" : "Lịch tự động") · \(full)")
        .accessibilityElement(children: .combine)
        .accessibilityValue(full)
    }
}
