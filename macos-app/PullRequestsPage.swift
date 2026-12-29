import AppKit
import SwiftUI

struct UnsuccessfulPRsView: View {
    @ObservedObject var model: AppModel
    let openGit: () -> Void
    @State private var search = ""
    @State private var statusFilter = Filter.all
    @State private var selectedRepo = ""
    @State private var selectedPRKey: PRKey?

    private enum Filter: String, CaseIterable {
        case all = "Tất cả", failed = "Build lỗi", paused = "Tạm dừng", running = "Đang build"

        func matches(_ pr: UnsuccessfulPullRequest) -> Bool {
            switch self {
            case .all: return true
            case .failed: return pr.isFailed
            case .paused: return pr.isPaused
            case .running: return pr.isInProgress
            }
        }
    }

    private var repositories: [String] { Set(model.unsuccessfulPRs.map(\.repository)).sorted() }

    private var filteredPRs: [UnsuccessfulPullRequest] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return model.unsuccessfulPRs.filter { pr in
            guard selectedRepo.isEmpty || pr.repository == selectedRepo, statusFilter.matches(pr) else { return false }
            guard !query.isEmpty else { return true }
            return [pr.title, pr.repository, pr.authorName, pr.sourceBranch, pr.targetBranch, "\(pr.id)"]
                .contains { $0.lowercased().contains(query) }
        }
    }

    private var currentPR: UnsuccessfulPullRequest? {
        let list = filteredPRs
        return list.first { $0.key == selectedPRKey } ?? list.first
    }

    var body: some View {
        let errors = [model.prsError, model.prRegistryError].filter { !$0.isEmpty }
        VStack(spacing: 0) {
            if model.unsuccessfulPRs.isEmpty {
                VStack(spacing: 0) {
                    if model.prsLoading {
                        ForEach(0..<5, id: \.self) { index in
                            if index > 0 { RowDivider(inset: 30) }
                            SkeletonRow()
                        }
                    } else if !errors.isEmpty {
                        // A failed read says nothing about how many PRs there are.
                        EmptyState(symbol: "exclamationmark.arrow.triangle.2.circlepath", title: "Chưa đọc được PR",
                                   message: errors.joined(separator: "\n"), tone: .warning, art: .retry) {
                            Button("Thử lại") { Task { await model.fetchUnsuccessfulPRs() } }.disabled(model.prsLoading)
                        }
                        .padding(.top, 60)
                    } else {
                        EmptyState(symbol: "arrow.triangle.pull", title: "Chưa có PR nào",
                                   message: "PR bạn tạo trong mục Git của app sẽ hiện ở đây. PR tạo từ trước không tự thêm vào.", art: .noPullRequests) {
                            Button("Mở Git", action: openGit)
                        }
                        .padding(.top, 60)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Space.page)
            } else {
                filters
                Hairline()
                ForEach(errors, id: \.self) { error in
                    InlineNotice(tone: .warning, title: "Chưa cập nhật được", message: error) {
                        Button("Thử lại") { Task { await model.fetchUnsuccessfulPRs() } }.disabled(model.prsLoading)
                    }
                    .padding([.horizontal, .top], Space.page).padding(.bottom, Space.m)
                }
                GeometryReader { proxy in
                    let wide = proxy.size.width >= wideDetail
                    HSplitView {
                        list.frame(minWidth: 320, idealWidth: wide ? 440 : 360, maxWidth: 520, maxHeight: .infinity)
                        Group {
                            if let pr = currentPR {
                                detail(pr, wide: wide).id(pr.key)
                            } else {
                                EmptyState(symbol: "line.3.horizontal.decrease.circle", title: "Không có PR phù hợp",
                                           message: "Đổi bộ lọc hoặc từ khóa tìm kiếm.", art: .noResults) {
                                    Button("Xóa bộ lọc") { search = ""; statusFilter = .all; selectedRepo = "" }
                                }
                            }
                        }
                        .fadeOnChange(of: currentPR?.key)
                        .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear {
            model.prDetailsVisible = true
            synchronizeSelection()
            if model.unsuccessfulPRs.isEmpty && !model.prsLoading {
                Task { await model.fetchUnsuccessfulPRs() }
            }
        }
        .onDisappear { model.prDetailsVisible = false }
        .onChange(of: selectedPRKey) { synchronizeSelection() }
        .onChange(of: selectedRepo) { synchronizeSelection() }
        .onChange(of: statusFilter) { synchronizeSelection() }
        .onChange(of: search) { synchronizeSelection() }
        .onChange(of: model.unsuccessfulPRs.map(\.key)) { synchronizeSelection() }
    }

    private func synchronizeSelection() {
        guard let pr = currentPR else { return }
        model.selectedPRId = pr.id
        model.selectedPRRepo = pr.repository
        model.pollPRs()
    }

    private var filters: some View {
        FilterBar {
            Picker("Trạng thái", selection: $statusFilter) {
                ForEach(Filter.allCases, id: \.self) { filter in
                    Text("\(filter.rawValue) \(model.unsuccessfulPRs.filter(filter.matches).count)").tag(filter)
                }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize().monospacedDigit()
            .help(AppPage.unfinishedPRs.summary)
        } tools: {
            if model.prsLoading { ProgressView().controlSize(.small).accessibilityLabel("Đang tải PR") }
            if repositories.count > 1 {
                ChoiceMenu(label: "Repo", value: selectedRepo.isEmpty ? "Mọi repo" : selectedRepo, selection: $selectedRepo) {
                    Text("Mọi repo").tag("")
                    ForEach(repositories, id: \.self) { Text($0).tag($0) }
                }
                .fixedSize()
            }
            SearchInput(label: "Tìm PR", prompt: "Tên, nhánh, tác giả, số PR", text: $search).frame(width: 220)
        }
    }

    private var list: some View {
        List(selection: Binding(get: { currentPR?.key }, set: { if let key = $0 { selectedPRKey = key } })) {
            ForEach(Array(filteredPRs.enumerated()), id: \.element.key) { index, pr in
                let status = statusPill(pr)
                HStack(alignment: .top, spacing: Space.m) {
                    ToneTile(symbol: status.symbol ?? status.tone.symbol, tone: status.tone)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: Space.s) {
                            Text("\(pr.repository) #\(String(pr.id))").font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
                                .lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 0)
                            Text(status.text).font(.system(size: 12, weight: .medium)).foregroundStyle(status.tone.color).fixedSize()
                        }
                        Text(pr.title).font(GPType.row).lineLimit(2)
                        Text("\(pr.sourceBranch) → \(pr.targetBranch)")
                            .font(GPType.meta).foregroundStyle(AppPalette.inkMuted).lineLimit(1).truncationMode(.middle)
                    }
                }
                .padding(.vertical, Space.s)
                .frame(minHeight: 60)
                .help("\(pr.repository) · \(pr.authorName)\n\(pr.sourceBranch) → \(pr.targetBranch)")
                .accessibilityElement(children: .combine)
                .entrance("prs", index: index)
                .tag(pr.key)
                .listRowSeparatorTint(AppPalette.hairline)
                .listSelection(pr.key == currentPR?.key)
            }
        }
        .listStyle(.inset).scrollContentBackground(.hidden)
        .fadeOnChange(of: statusFilter)
    }

    private func statusPill(_ pr: UnsuccessfulPullRequest) -> StateLabel {
        if pr.isFailed { return StateLabel(pr.failedCount > 0 ? "\(pr.failedCount) lỗi" : "Lỗi", tone: .danger) }
        if pr.isPaused { return StateLabel(pr.pausedCount > 0 ? "\(pr.pausedCount) tạm dừng" : "Tạm dừng", tone: .warning, symbol: "pause.circle.fill") }
        if pr.isInProgress { return StateLabel("Đang build", tone: .info, symbol: "arrow.triangle.2.circlepath.circle.fill") }
        if pr.summaryState == "SUCCESS" { return StateLabel("Build đạt", tone: .success) }
        if pr.summaryState == "STOPPED" { return StateLabel("Đã dừng", tone: .neutral, symbol: "stop.circle.fill") }
        return StateLabel("Chưa rõ", tone: .neutral, symbol: "questionmark.circle.fill")
    }

    private func detail(_ pr: UnsuccessfulPullRequest, wide: Bool) -> some View {
        let status = statusPill(pr)
        return ScrollView {
            VStack(alignment: .leading, spacing: Space.page) {
                VStack(alignment: .leading, spacing: 10) {
                    FitLine(minLeading: 120) {
                        Text("\(pr.repository) #\(String(pr.id))").foregroundStyle(AppPalette.inkMuted).textSelection(.enabled)
                            .lineLimit(1).truncationMode(.middle).help("\(pr.repository) #\(String(pr.id))")
                        HStack(spacing: Space.s) {
                            IconButton(label: "Kiểm tra lại build của PR này", symbol: "arrow.clockwise") {
                                Task { await model.refreshBuildsForPR(pr) }
                            }
                            if let url = URL(string: pr.htmlUrl) {
                                Button("Mở trên Bitbucket") { NSWorkspace.shared.open(url) }.buttonStyle(.primaryAction)
                            }
                        }
                    }
                    Text(pr.title).font(GPType.title).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    FitLine(minLeading: 80) {
                        StateLabel(status.text, tone: status.tone, symbol: status.symbol, emphasis: true)
                        pollStatus(pr)
                    }
                    if let error = model.prPollInfo[pr.key]?.error, !error.isEmpty {
                        InlineNotice(tone: .warning, title: "Đang hiện dữ liệu cũ", message: error)
                    }
                }
                BranchPath(source: pr.sourceBranch, target: pr.targetBranch)
                VStack(spacing: Space.xs) {
                    InfoRow(label: "Tác giả", value: pr.authorName)
                    if let commit = pr.commitHash, !commit.isEmpty {
                        InfoRow(label: "Commit", value: String(commit.prefix(10)), monospaced: true)
                    }
                    if !pr.updatedDate.isEmpty { InfoRow(label: "Cập nhật", value: formatDisplayDate(pr.updatedDate)) }
                }
                SectionGroup("Build") {
                    if pr.builds.isEmpty {
                        ActivityRow(symbol: "hammer", title: "Chưa có build",
                                    metadata: pr.statusReason.isEmpty
                                    ? "Commit có thể chưa kích hoạt pipeline, hoặc tài khoản chưa có quyền đọc build." : pr.statusReason)
                    }
                    ForEach(Array(pr.builds.enumerated()), id: \.offset) { index, item in
                        if index > 0 { RowDivider(inset: 32) }
                        buildRow(item)
                    }
                }
                DisclosureGroup("Cách app theo dõi PR") {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text(model.isAppCreated(pr) ? "PR này được tạo từ app bằng tài khoản hiện tại."
                             : "PR này chỉ được theo dõi, chưa được ghi nhận là tạo từ app bằng tài khoản hiện tại.")
                        Text("Pipeline bị dừng được tự chạy lại một lần khi các job khác đã xong (cần Cookie). Bước chờ duyệt thủ công không tự chạy tiếp.")
                        Text("PR mới được kiểm tra nhanh trong 90 giây đầu; sau đó PR đang chọn cập nhật mỗi 30 giây, các PR khác chậm hơn.")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, Space.s)
                }
                .foregroundStyle(AppPalette.inkMuted)
            }
            .font(GPType.body)
            .padding(Space.page)
            .frame(maxWidth: 800, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: wide ? .center : .leading)
        }
    }

    @ViewBuilder private func pollStatus(_ pr: UnsuccessfulPullRequest) -> some View {
        if let info = model.prPollInfo[pr.key] {
            let stale = info.updated.map {
                Date().timeIntervalSince($0) > max(90, Double(model.unsuccessfulPRs.count) * 60 + 30)
            } ?? false
            HStack(spacing: Space.s) {
                if info.loading { ProgressView().controlSize(.mini) }
                Text(info.updated.map { "Kiểm tra lúc \(clockTime($0, seconds: true))\(stale ? " · dữ liệu cũ" : "")" }
                     ?? "Đang kiểm tra…")
                if !pr.statusReason.isEmpty { Text("· \(pr.statusReason)").textSelection(.enabled) }
            }
            .font(GPType.meta).monospacedDigit().foregroundStyle(AppPalette.inkMuted)
        } else {
            Text("Chưa có kết quả kiểm tra").font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
        }
    }

    private func buildRow(_ item: PRBuildStatusItem) -> some View {
        let (label, tone, symbol): (String, Tone, String) =
            item.isFailed ? ("Lỗi", .danger, "xmark.circle.fill")
            : item.isPaused ? ("Tạm dừng", .warning, "pause.circle.fill")
            : item.isInProgress ? ("Đang chạy", .info, "arrow.triangle.2.circlepath")
            : item.isSuccess ? ("Thành công", .success, "checkmark.circle.fill")
            : (item.kind == .stopped ? "Đã dừng" : "Không xác định", .neutral, "questionmark.circle")
        let hint = item.isPaused ? "Nếu deployment chờ job khác, có thể cần Resume khi job đó xong." : ""
        let time = (item.updated_on ?? item.created_on).map(formatDisplayDate) ?? ""
        let detail = [item.description ?? "", hint, time].filter { !$0.isEmpty }.joined(separator: " · ")
        return ActivityRow(symbol: symbol, tone: tone, title: item.name.isEmpty ? item.key : item.name, metadata: detail) {
            Text(label).font(GPType.control).foregroundStyle(tone.color).fixedSize()
            if let link = item.url, let url = URL(string: link) {
                Button(item.isFailed ? "Xem log" : "Mở") { NSWorkspace.shared.open(url) }.controlSize(.small)
            }
        }
        .help("Check key: \(item.key)")
    }
}

/// The two ends of a PR, drawn as the line it will merge along.
private struct BranchPath: View {
    let source: String
    let target: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Image(systemName: "arrow.triangle.branch").font(.system(size: 14, weight: .medium)).foregroundStyle(AppPalette.blue)
                .accessibilityHidden(true)
            Text(source).fixedSize(horizontal: false, vertical: true)
            Image(systemName: "arrow.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(AppPalette.inkMuted)
                .accessibilityHidden(true)
            Text(target).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.system(size: 13, weight: .medium, design: .monospaced))
        .textSelection(.enabled)
        .padding(.horizontal, Space.l).padding(.vertical, Space.m)
        .insetSurface()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Nhánh \(source) vào \(target)")
    }
}

struct DeploymentQueueView: View {
    @ObservedObject var model: AppModel
    let signIn: () -> Void

    private var state: (text: String, tone: Tone) {
        switch model.queueState {
        case .running: return model.queueProblem.isEmpty ? ("Đang tự chạy", .success) : ("Đang thử lại", .warning)
        case .paused: return ("Đã tạm dừng", .neutral)
        case .needsLogin: return ("Cần đăng nhập Bitbucket", .warning)
        case .waiting: return ("Đợi kết nối server", .neutral)
        }
    }

    private var detail: String {
        switch model.queueState {
        case .running:
            if !model.queueProblem.isEmpty { return model.queueProblem }
            guard let last = model.queueLastScan else { return "Đang quét lần đầu…" }
            return "Quét gần nhất \(last.formatted(date: .omitted, time: .standard)). Tối đa một bước mỗi 30 giây, chỉ chạy khi app đang mở."
        case .paused: return "Không quét và không chạy bước nào cho tới khi bạn bấm Tiếp tục."
        case .needsLogin: return "Đăng nhập xong hàng đợi tự chạy tiếp."
        case .waiting: return "Hàng đợi tự chạy lại khi có kết nối."
        }
    }

    private var scope: String {
        let workspaces = model.queueWorkspaces.joined(separator: ", ")
        return [model.queueReviewerName.isEmpty ? "" : "PR giao cho \(model.queueReviewerName)",
                workspaces.isEmpty ? "" : "Workspace \(workspaces)"].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var emptyText: String {
        switch model.queueState {
        case .running:
            if !model.queueProblem.isEmpty { return "Chưa đọc được hàng đợi. App đang tự thử lại." }
            return model.queueLastScan == nil ? "Đang kiểm tra…" : "Không có nhánh chờ. Nhánh mới sẽ hiện ở lần quét tới."
        case .paused: return "Hàng đợi đang tạm dừng."
        case .needsLogin: return "Đăng nhập Bitbucket để kiểm tra hàng đợi."
        case .waiting: return "Đợi kết nối server."
        }
    }

    // MARK: Stages

    /// Lines the queue itself wrote when Bitbucket took a step. The log is newest first.
    private var accepted: [String] { model.queueLog.filter { $0.contains("Bitbucket đã nhận · ") } }

    private var stages: [Stage] {
        let count = model.queueItems.count
        let running = model.queueState == .running
        let failed = running && !model.queueProblem.isEmpty
        let scan: Stage
        switch model.queueState {
        case .paused: scan = Stage(id: "scan", symbol: "magnifyingglass", title: "Quét PR", detail: "Đang tạm dừng", state: .blocked)
        case .needsLogin: scan = Stage(id: "scan", symbol: "magnifyingglass", title: "Quét PR", detail: "Cần đăng nhập", state: .blocked)
        case .waiting: scan = Stage(id: "scan", symbol: "magnifyingglass", title: "Quét PR", detail: "Đợi kết nối server", state: .idle)
        case .running:
            let last = model.queueLastScan.map { "Lúc \(clockTime($0, seconds: true))" }
            scan = Stage(id: "scan", symbol: "magnifyingglass", title: "Quét PR",
                         detail: model.queueBusy ? "Đang quét…" : failed ? "Lỗi, đang thử lại" : last ?? "Đang chờ lần đầu",
                         state: model.queueBusy ? .active : failed ? .failed : last == nil ? .idle : .done)
        }
        return [
            scan,
            Stage(id: "wait", symbol: "tray.full", title: "Chờ tới lượt",
                  detail: count == 0 ? "Không có nhánh chờ" : "\(count) nhánh",
                  state: count == 0 ? .idle : running ? .done : .blocked),
            Stage(id: "send", symbol: "paperplane", title: "Chạy bước kế",
                  detail: count == 0 ? "Chưa có việc" : running ? "Tối đa 1 bước mỗi 30 giây" : "Đang giữ lại",
                  state: count == 0 ? .idle : running && !failed ? .next : .blocked),
            Stage(id: "done", symbol: "checkmark.seal", title: "Bitbucket nhận",
                  detail: accepted.isEmpty ? "Chưa có trong phiên này" : "\(accepted.count) bước trong phiên này",
                  state: accepted.isEmpty ? .idle : .done)
        ]
    }

    // MARK: Page

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 900
            PageBody {
                overview
                let columns = wide ? AnyLayout(ShareColumns(shares: [56, 44], spacing: Space.xl, top: true))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xl))
                columns {
                    waiting
                    log
                }
            }
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 0) {
            FitLine(minLeading: 300) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: Space.m) {
                        Text("Tự chạy hàng đợi").font(GPType.inspector).accessibilityAddTraits(.isHeader)
                        StateLabel(state.text, tone: state.tone, emphasis: true)
                    }
                    Text(detail).font(GPType.body).foregroundStyle(AppPalette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    if !scope.isEmpty {
                        Text(scope).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: Space.s) {
                    if model.queueState == .needsLogin {
                        Button(model.bitbucketConnecting ? "Đang kết nối lại…" : "Kết nối lại Bitbucket", action: signIn)
                            .buttonStyle(.primaryAction).disabled(model.bitbucketConnecting)
                    }
                    Button { model.setQueuePaused(!model.queuePaused) } label: {
                        Label(model.queuePaused ? "Tiếp tục" : "Tạm dừng", systemImage: model.queuePaused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(ActionButtonStyle(prominent: model.queuePaused))
                }
            }
            .padding(Space.page)
            Hairline()
            StageLine(stages: stages).padding(.vertical, Space.xl).padding(.horizontal, Space.s)
        }
        .insetSurface()
    }

    private var waiting: some View {
        // An empty list says nothing until a scan has succeeded.
        let known = model.queueState == .running && model.queueProblem.isEmpty && model.queueLastScan != nil
        return SectionGroup("Đang chờ (\(model.queueItems.count))",
                     detail: "PR cùng nhánh nguồn và commit dùng chung một lượt, vào dev, qc hoặc uat.", inset: true) {
            if model.queueItems.isEmpty {
                EmptyState(symbol: "tray", title: known ? "Hàng đợi trống" : "Chưa có dữ liệu hàng đợi",
                           message: emptyText, tone: known ? .info : .neutral, art: .emptyQueue)
            }
            ForEach(Array(model.queueItems.enumerated()), id: \.element) { index, item in
                if index > 0 { RowDivider(inset: 60) }
                QueueItemRow(item: QueueItem(item), position: index + 1).entrance("queue", index: index)
            }
        }
    }

    private var log: some View {
        SectionGroup("Nhật ký phiên này", detail: "Mới nhất ở trên cùng.", inset: true) {
            if model.queueLog.isEmpty {
                Text("Chưa có hoạt động.").foregroundStyle(AppPalette.inkMuted).padding(Space.l)
            } else {
                LogText(lines: model.queueLog, empty: "").padding(Space.l)
            }
        } trailing: {
            Button("Xóa nhật ký") { model.queueLog = [] }.disabled(model.queueLog.isEmpty)
        }
    }
}

/// The parts of a queue label, "repo · nhánh · commit → đích · PR #n · build #n".
/// A label of another shape is shown as it is.
private struct QueueItem {
    let label: String
    var repository = ""
    var branch = ""
    var commit = ""
    var target = ""
    var references = ""

    init(_ label: String) {
        self.label = label
        let sides = label.components(separatedBy: " → ")
        guard sides.count == 2 else { return }
        let left = sides[0].components(separatedBy: " · "), right = sides[1].components(separatedBy: " · ")
        guard left.count == 3, right.count == 3 else { return }
        (repository, branch, commit) = (left[0], left[1], left[2])
        target = right[0]
        references = right.dropFirst().joined(separator: " · ")
    }
}

private struct QueueItemRow: View {
    let item: QueueItem
    let position: Int

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            Text("\(position)").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                .foregroundStyle(position == 1 ? AppPalette.onFill : AppPalette.inkMuted)
                .frame(width: 28, height: 28)
                .background(position == 1 ? AppPalette.accentFill : AppPalette.subtleFill, in: Circle())
                .accessibilityLabel(position == 1 ? "Lượt kế tiếp" : "Lượt \(position)")
            if item.target.isEmpty {
                Text(item.label).font(GPType.row).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 28)
                Spacer(minLength: 0)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.branch).font(GPType.row).fixedSize(horizontal: false, vertical: true)
                    Text("\(item.repository) · \(item.references)").foregroundStyle(AppPalette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(item.commit).font(GPType.mono).foregroundStyle(AppPalette.inkMuted)
                }
                .font(GPType.body).textSelection(.enabled)
                Spacer(minLength: Space.s)
                Image(systemName: "arrow.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(AppPalette.inkMuted)
                    .frame(height: 22).accessibilityHidden(true)
                EnvironmentBadge(identity: EnvironmentIdentity(item.target))
            }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.m)
    }
}

/// Bounded, selectable log area.
struct LogText: View {
    let lines: [String]
    let empty: String

    var body: some View {
        if lines.isEmpty {
            Text(empty).font(GPType.body).foregroundStyle(AppPalette.inkMuted)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { row in
                        Text(row.element).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .font(GPType.mono).textSelection(.enabled)
            }
            .frame(maxHeight: 260)
        }
    }
}
