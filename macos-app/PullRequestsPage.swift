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
                                   message: errors.joined(separator: "\n"), tone: .warning) {
                            Button("Thử lại") { Task { await model.fetchUnsuccessfulPRs() } }.disabled(model.prsLoading)
                        }
                        .padding(.top, 60)
                    } else {
                        EmptyState(symbol: "arrow.triangle.pull", title: "Chưa có PR nào",
                                   message: "PR bạn tạo trong mục Git của app sẽ hiện ở đây. PR tạo từ trước không tự thêm vào.") {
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
                                           message: "Đổi bộ lọc hoặc từ khóa tìm kiếm.") {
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
    @FocusState private var focus: Field?

    private enum Field { case workspace, reviewer }

    private var locked: Bool { model.queueActive || model.queueBusy }
    private var workspaceValid: Bool {
        model.queueWorkspace.range(of: #"^[a-zA-Z0-9_-]+$"#, options: .regularExpression) != nil
    }
    private var reviewerValid: Bool { UUID(uuidString: model.queueReviewer) != nil }

    var body: some View {
        PageBody {
            SectionGroup("Quét hàng đợi",
                         detail: "PR đang mở giao cho reviewer bên dưới. PR vào dev, qc, uat cùng nhánh nguồn và commit dùng chung một lượt.",
                         inset: true) {
                VStack(alignment: .leading, spacing: Space.l) {
                    HStack(alignment: .top, spacing: Space.l) {
                        LabeledInput(label: "Workspace",
                                     error: workspaceValid || model.queueWorkspace.isEmpty ? "" : "Chỉ dùng chữ, số, _ và -") {
                            TextField("Workspace", text: $model.queueWorkspace).focused($focus, equals: .workspace)
                                .fieldChrome(focused: focus == .workspace, invalid: !workspaceValid && !model.queueWorkspace.isEmpty)
                        }
                        .frame(width: 260)
                        LabeledInput(label: "Reviewer UUID",
                                     error: reviewerValid || model.queueReviewer.isEmpty ? "" : "UUID chưa đúng định dạng") {
                            TextField("Reviewer UUID", text: $model.queueReviewer).focused($focus, equals: .reviewer).monospaced()
                                .fieldChrome(focused: focus == .reviewer, invalid: !reviewerValid && !model.queueReviewer.isEmpty)
                        }
                    }
                    .disabled(locked)
                }
                .padding(Space.l)
                Hairline()
                FitLine(minLeading: 300) {
                    HStack(spacing: Space.m) {
                        Toggle("Tự chạy tiếp", isOn: $model.queueLive)
                            .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(AppPalette.switchOn).disabled(locked)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text("Tự chạy tiếp").font(GPType.control).accessibilityHidden(true)
                            Text(model.queueLive ? "Tối đa một bước mỗi 30 giây. Giữ app mở để tiếp tục quét."
                                 : "Xem thử: chỉ đọc dữ liệu Bitbucket, không chạy gì.")
                                .font(GPType.meta).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    HStack(spacing: Space.m) {
                        if model.queueBusy { ProgressView().controlSize(.small) }
                        StateLabel(model.queueActive ? "Đang quét mỗi 30 giây" : "Đã dừng", tone: model.queueActive ? .success : .neutral)
                        Button(model.queueActive ? "Dừng" : model.queueLive ? "Bật tự động" : "Xem thử") { model.toggleQueue() }
                            .buttonStyle(ActionButtonStyle(prominent: !model.queueActive))
                            .disabled(!model.queueActive && (model.queueBusy || !workspaceValid || !reviewerValid))
                    }
                }
                .padding(Space.l)
            }
            ShareColumns(shares: [45, 55], spacing: Space.xl, top: true) {
                SectionGroup("Đang chờ (\(model.queueItems.count))") {
                    Hairline()
                    if model.queueItems.isEmpty {
                        Label(model.queueBusy ? "Đang kiểm tra…" : model.queueActive ? "Không có nhánh chờ. Nhánh mới sẽ hiện ở lần quét tới."
                              : "Quét đang tắt. Bật quét để kiểm tra hàng đợi.", systemImage: "tray")
                            .foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, Space.l)
                    }
                    ForEach(Array(model.queueItems.enumerated()), id: \.element) { index, item in
                        if index > 0 { RowDivider(inset: 36) }
                        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                            Text("\(index + 1)").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(index == 0 ? AppPalette.blue : AppPalette.inkMuted).frame(width: 24, alignment: .trailing)
                            Text(item).font(GPType.row).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, Space.m)
                    }
                }
                SectionGroup("Nhật ký phiên này") {
                    Hairline()
                    LogText(lines: model.queueLog, empty: "Chưa có hoạt động.").padding(.vertical, Space.m)
                } trailing: {
                    Button("Xóa nhật ký") { model.queueLog = [] }.disabled(model.queueLog.isEmpty)
                }
            }
        }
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
