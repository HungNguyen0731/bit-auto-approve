import SwiftUI

extension AppView {
    var jobsPage: some View {
        GeometryReader { proxy in
            PageBody(maxWidth: 1160, spacing: Space.l) {
                if model.jobs.isEmpty {
                    if model.busy {
                        SectionGroup("Đang tải job") { ForEach(0..<4, id: \.self) { _ in SkeletonRow() } }
                    } else {
                        EmptyState(symbol: "checkmark.seal", title: "Chưa có job",
                                   message: "Tạo job Dry Run đầu tiên để kiểm tra rule và kết nối Bitbucket.", art: .approval) {
                            Button("Tạo job…") { newJob() }.buttonStyle(.primaryAction)
                        }
                        .padding(.top, 40)
                    }
                } else {
                    jobsSummary
                    LazyVStack(spacing: Space.l) {
                        ForEach(Array(model.jobs.enumerated()), id: \.element.id) { index, job in
                            jobCard(job, wide: proxy.size.width >= 900).entrance("jobs", index: index)
                        }
                    }
                }
                if model.jobs.contains(where: { $0.executionMode != "worker" }) {
                    Label("Job Server cũ cần chuyển sang Mac Worker và kiểm tra Dry Run trước khi bật lại.", systemImage: "info.circle")
                        .foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var jobsSummary: some View {
        let on = model.jobs.filter(\.enabled)
        let live = on.filter { !$0.dryRun }.count
        return FitLine(minLeading: 260) {
            Text("Mỗi job dùng một Worker; Worker chạy lần lượt từng job.").foregroundStyle(AppPalette.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.l) {
                StateLabel("\(live) đang chạy thật", tone: live > 0 ? .success : .neutral, symbol: "bolt.fill")
                StateLabel("\(on.count - live) chạy thử", tone: on.count > live ? .warning : .neutral, symbol: "eye")
                StateLabel("\(model.jobs.count - on.count) tạm dừng", tone: .neutral, symbol: "pause.circle")
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Live and Dry Run differ in colour, symbol and words, so one is never read as the other.
    private func jobMode(_ job: Job) -> (text: String, note: String, tone: Tone, symbol: String) {
        job.dryRun ? ("Dry Run", "Chỉ mô phỏng, không gửi gì lên Bitbucket", .warning, "eye")
            : ("Chạy thật", "Approve thật trên Bitbucket", .success, "bolt.fill")
    }

    private func jobCard(_ job: Job, wide: Bool) -> some View {
        let runsHere = job.executionMode == "worker" && job.workerId == model.localWorkerId && !(job.accountId ?? "").isEmpty
        let mode = jobMode(job)
        let run = model.runs.first { $0.jobId == job.id }
        return VStack(alignment: .leading, spacing: 0) {
            FitLine(minLeading: 300) {
                HStack(alignment: .top, spacing: Space.m) {
                    IconTile(symbol: job.enabled ? mode.symbol : "pause.fill", tone: job.enabled ? mode.tone : .neutral, size: 40)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(job.name).font(GPType.section).fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        HStack(spacing: Space.s) {
                            StateLabel(mode.text, tone: mode.tone, symbol: mode.symbol, emphasis: true).help(mode.note)
                            StateLabel(job.enabled ? "Đang bật" : "Tạm dừng", tone: job.enabled ? .success : .neutral,
                                       symbol: job.enabled ? "checkmark.circle.fill" : "pause.circle.fill")
                        }
                        if let description = job.description, !description.isEmpty {
                            Text(description).foregroundStyle(AppPalette.inkMuted).lineLimit(2).help(description)
                        }
                    }
                }
                HStack(spacing: Space.s) {
                    if runsHere {
                        Button {
                            Task {
                                model.selectedWorkerId = job.workerId ?? ""
                                await model.runJob(job)
                                openRun(nil)
                            }
                        } label: { Label(job.dryRun ? "Chạy thử" : "Chạy ngay", systemImage: "play.fill") }
                    } else {
                        Button("Thiết lập Mac…") { setUpOnThisMac(job) }
                    }
                    RowMenu(label: "Thao tác khác với \(job.name)") {
                        Button(job.enabled ? "Tạm dừng" : "Bật lại") { Task { await model.toggle(job) } }
                        Button("Sửa…") { edit(JobDraft(job)) }
                        Button("Nhân bản…") { copy(job) }
                        Divider()
                        Button("Xóa…", role: .destructive) { jobToDelete = job }
                    }
                }
            }
            .padding(Space.l)
            Hairline()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.l, alignment: .topLeading), count: wide ? 4 : 2),
                      alignment: .leading, spacing: Space.l) {
                jobFact("Phạm vi", "\(job.rules.repositories.count) repo", note: job.rules.repositories.joined(separator: ", "),
                        help: job.rules.repositories.joined(separator: "\n"))
                jobFact("Lịch", intervalText(job.intervalSeconds),
                        note: model.workers.first { $0.id == job.workerId }?.name ?? "Chưa gán Worker")
                jobFact("Tự merge", mergeText(job), note: job.autoMergeOnSuccessfulBuild == true && job.dryRun ? "Dry Run không merge" : "")
                jobLastRun(job, run)
            }
            .padding(Space.l)
        }
        .insetSurface()
    }

    private func jobFact(_ label: String, _ value: String, note: String, help: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
            Text(value).font(GPType.row).monospacedDigit().fixedSize(horizontal: false, vertical: true)
            if !note.isEmpty { Text(note).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).lineLimit(2) }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .help(help ?? note)
        .accessibilityElement(children: .combine)
    }

    /// The loaded history belongs to the selected Worker, so a job of another one may only have a time.
    @ViewBuilder private func jobLastRun(_ job: Job, _ run: WorkerRun?) -> some View {
        let time = run?.createdAt ?? job.lastRunAt
        let next = nextRun(job, after: time)
        if let run {
            Button { openRun(run.executionId) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Lần chạy gần nhất").font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
                    HStack(spacing: 5) {
                        Image(systemName: runSymbol(run.status)).font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(runTone(run.status).color).accessibilityHidden(true)
                        Text("\(runLabel(run.status)) · \(relativeDate(run.createdAt))").font(GPType.row)
                            .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                    }
                    if !next.isEmpty { Text(next).font(GPType.meta).foregroundStyle(AppPalette.inkMuted) }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Mở lượt chạy lúc \(displayDate(run.createdAt))")
        } else {
            jobFact("Lần chạy gần nhất", time.map(relativeDate) ?? "Chưa ghi nhận", note: next, help: time.map(displayDate))
        }
    }

    /// The server gives no next time, so this is the last one plus the interval and says so.
    private func nextRun(_ job: Job, after time: String?) -> String {
        guard job.enabled else { return "Không có lịch khi tạm dừng" }
        guard let last = time.flatMap(parsedDate) else { return "" }
        let next = last.addingTimeInterval(Double(job.intervalSeconds))
        return next > Date() ? "Dự kiến chạy tiếp khoảng \(clockTime(next))" : ""
    }

    private func mergeText(_ job: Job) -> String {
        guard job.autoMergeOnSuccessfulBuild == true else { return "Không" }
        let branches = (job.rules.mergeTargetBranches ?? []).joined(separator: ", ")
        return branches.isEmpty ? "Chưa chọn branch" : "Vào \(branches)"
    }

    private func intervalText(_ seconds: Int) -> String {
        if seconds >= 3600, seconds % 3600 == 0 { return "Mỗi \(seconds / 3600) giờ" }
        if seconds >= 60, seconds % 60 == 0 { return "Mỗi \(seconds / 60) phút" }
        return "Mỗi \(seconds) giây"
    }

    private func edit(_ draft: JobDraft, hint: String = "") {
        draftJob = draft
        jobError = hint
        ownerPassword = ""
        showingJob = true
    }

    /// Opens the filled form; nothing is created until it is saved. Paused and Dry Run, because two live jobs
    /// with the same rules would work on the same pull requests.
    func copy(_ job: Job) {
        var draft = JobDraft(job)
        draft.id = nil
        draft.copiedFrom = job.name
        draft.name = JobCopy.name(of: job.name, existing: model.jobs.map(\.name))
        // Only this Mac's Worker can be chosen here.
        draft.workerId = model.localWorkerId ?? ""
        if !model.accounts.contains(where: { $0.id == draft.accountId }) { draft.accountId = "" }
        draft.enabled = false
        draft.dryRun = true
        edit(draft)
    }

    private func setUpOnThisMac(_ job: Job) {
        var draft = JobDraft(job)
        draft.workerId = model.localWorkerId ?? ""
        draft.enabled = false
        draft.dryRun = true
        edit(draft, hint: "Chọn account và Worker của Mac này, sau đó kiểm tra Dry Run.")
    }

    // MARK: Job form

    var jobForm: some View {
        VStack(spacing: 0) {
            Form {
                Section(draftJob.copiedFrom != nil ? "Nhân bản job" : draftJob.id == nil ? "Job mới" : "Sửa job") {
                    if let original = draftJob.copiedFrom {
                        formNote("Đã chép cài đặt từ “\(original)”. Bản sao đang tạm dừng và ở Dry Run; bật ở mục Lịch chạy khi bạn sẵn sàng.", .info)
                    }
                    TextField("Tên job", text: $draftJob.name)
                    TextField("Mô tả", text: $draftJob.description, prompt: Text("Tùy chọn"))
                    Picker("Tài khoản Bitbucket", selection: $draftJob.accountId) {
                        Text("Chọn tài khoản").tag("")
                        ForEach(model.accounts) { Text($0.name).tag($0.id) }
                    }
                    Picker("Mac Worker", selection: $draftJob.workerId) {
                        Text("Chọn Worker").tag("")
                        ForEach(model.workers.filter { $0.revokedAt == nil && $0.id == model.localWorkerId }) { worker in
                            Text("\(worker.name) (\(worker.state)\(worker.supportsAccountLeases == true ? "" : ", cần nâng cấp"))").tag(worker.id)
                        }
                    }
                    if model.localWorkerId == nil {
                        formNote("Mac này chưa ghép Worker với server đang chọn. Vào Cài đặt để ghép trước.", .warning)
                    }
                }
                Section {
                    TextField("Repository", text: $draftJob.repositories, prompt: Text("workspace/repo, ngăn bằng dấu phẩy"))
                    TextField("Branch đích", text: $draftJob.targetBranches, prompt: Text("dev, main, release/*"))
                    TextField("Số approval tối thiểu", value: $draftJob.minApprovals, format: .number)
                        .onChange(of: draftJob.minApprovals) { _, value in draftJob.minApprovals = min(max(value, 0), 20) }
                    Toggle("Bỏ qua PR của chính tài khoản", isOn: $draftJob.excludeSelf)
                    Toggle("Bỏ qua Draft", isOn: $draftJob.ignoreDrafts)
                    Toggle("Bỏ qua PR conflict", isOn: $draftJob.ignoreConflicts)
                    DisclosureGroup("Bộ lọc nâng cao") {
                        TextField("Branch nguồn", text: $draftJob.sourceBranches, prompt: Text("Để trống = tất cả"))
                        TextField("Chỉ nhận tác giả", text: $draftJob.authors, prompt: Text("Để trống = tất cả"))
                        TextField("Loại trừ tác giả", text: $draftJob.blockedAuthors)
                        TextField("Tiêu đề phải có", text: $draftJob.titleIncludes)
                        TextField("Tiêu đề loại trừ", text: $draftJob.titleExcludes)
                    }
                } header: { Text("Chọn PR nào") } footer: {
                    Text("Worker approve khi commit nguồn có ít nhất một pipeline PR hoặc deployment thành công.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Section("Lịch chạy") {
                    Toggle("Bật lịch tự động", isOn: $draftJob.enabled)
                    Stepper("Chu kỳ: \(intervalText(draftJob.intervalSeconds).replacingOccurrences(of: "Mỗi ", with: ""))", value: $draftJob.intervalSeconds, in: 10...86400, step: 5)
                    Toggle("Dry Run: chỉ mô phỏng, chưa approve thật", isOn: $draftJob.dryRun)
                    if !draftJob.dryRun {
                        formNote("Chạy thật: Worker sẽ approve các PR khớp rule trên Bitbucket.", .warning)
                    }
                }
                Section("Merge") {
                    Toggle("Tự merge sau approve và CI thành công", isOn: $draftJob.autoMergeOnSuccessfulBuild)
                    if draftJob.autoMergeOnSuccessfulBuild {
                        TextField("Branch được merge", text: $draftJob.mergeTargetBranches, prompt: Text("dev, qc (không nhập uat)"))
                        formNote("Chỉ merge PR khớp rule, có CI xanh, được tài khoản này approve và commit nguồn không đổi. Để trống danh sách branch sẽ không merge. Dry Run không merge.", .warning)
                        if !workerCanMerge {
                            formNote("Worker cần được cập nhật. Vào Cài đặt → Worker → Nâng cấp trước khi lưu.", .danger)
                        }
                    }
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).tint(AppPalette.switchOn)
            formFooter(error: jobError, submitting: jobSubmitting,
                       saveTitle: model.needsReauth ? "Đăng nhập và lưu" : "Lưu job", canSave: canSaveJob,
                       cancel: { showingJob = false }, save: submitJob)
        }
        .frame(width: 640, height: 660)
        .background(AppPalette.canvas)
    }

    private var workerCanMerge: Bool {
        model.workers.first { $0.id == draftJob.workerId }?.supportsAutoMerge == true
    }

    private var canSaveJob: Bool {
        !draftJob.name.isEmpty && hasItems(draftJob.repositories) && !draftJob.accountId.isEmpty && !draftJob.workerId.isEmpty
            && (!draftJob.autoMergeOnSuccessfulBuild || (hasItems(draftJob.mergeTargetBranches) && workerCanMerge))
    }

    private func hasItems(_ list: String) -> Bool {
        list.split(separator: ",").contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private func submitJob() {
        jobError = ""
        jobSubmitting = true
        Task {
            defer { jobSubmitting = false }
            guard await signInAgainIfNeeded() else { jobError = model.message; return }
            if await model.saveJob(draftJob) { showingJob = false } else { jobError = model.message }
        }
    }

    // MARK: Account form

    var accountForm: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Tên gợi nhớ", text: $draftAccount.name)
                    Picker("Cách xác thực", selection: $draftAccount.authType) {
                        Text("Phiên đăng nhập (Cookie + CSRF)").tag("session")
                        Text("Bearer token").tag("bearer")
                        Text("Basic (username + token)").tag("basic")
                    }
                    if draftAccount.authType == "basic" {
                        TextField("Username hoặc email", text: $draftAccount.username)
                    }
                    if draftAccount.authType == "session" {
                        LabeledContent("Đăng nhập trong app") {
                            Button("Mở Bitbucket…") {
                                showingAccount = false
                                model.signInBitbucket(draftAccount.id, forPipeline: false)
                            }
                        }
                        SecureField("Cookie", text: $draftAccount.cookie,
                                    prompt: Text(draftAccount.id == nil ? "Dán Session Cookie" : "Để trống nếu giữ nguyên"))
                        SecureField("CSRF token", text: $draftAccount.csrfToken, prompt: Text("Để trống nếu cookie có csrftoken"))
                    } else {
                        SecureField("Token", text: $draftAccount.token,
                                    prompt: Text(draftAccount.id == nil ? "Dán token" : "Để trống nếu giữ nguyên"))
                    }
                } header: {
                    Text(draftAccount.id == nil ? "Thêm tài khoản Bitbucket" : "Sửa tài khoản Bitbucket")
                } footer: {
                    Text("Token được mã hóa trên server và trong kho bảo mật của máy này.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).tint(AppPalette.switchOn)
            formFooter(error: accountError, submitting: accountSubmitting,
                       saveTitle: model.needsReauth ? "Đăng nhập và lưu" : "Lưu", canSave: canSaveAccount,
                       cancel: { showingAccount = false }, save: submitAccount)
        }
        .frame(width: 540, height: model.needsReauth ? 500 : 430)
        .background(AppPalette.canvas)
    }

    private var canSaveAccount: Bool {
        func filled(_ text: String) -> Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard filled(draftAccount.name) else { return false }
        if draftAccount.authType == "basic", !filled(draftAccount.username) { return false }
        guard draftAccount.id == nil else { return true }
        return draftAccount.authType == "session" ? filled(draftAccount.cookie) : !draftAccount.token.isEmpty
    }

    private func submitAccount() {
        accountError = ""
        accountSubmitting = true
        Task {
            defer { accountSubmitting = false }
            guard await signInAgainIfNeeded() else { accountError = model.message; return }
            guard await model.saveAccount(draftAccount) else { accountError = model.message; return }
            draftAccount.token = ""
            draftAccount.cookie = ""
            draftAccount.csrfToken = ""
            showingAccount = false
        }
    }

    // MARK: Shared form parts

    private func signInAgainIfNeeded() async -> Bool {
        guard model.needsReauth else { return true }
        let signedIn = await model.reauthenticate(ownerPassword)
        ownerPassword = ""
        return signedIn
    }

    func formNote(_ text: String, _ tone: Tone) -> some View {
        Label(text, systemImage: tone.symbol).font(GPType.meta).foregroundStyle(tone.color)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func formFooter(error: String, submitting: Bool, saveTitle: String, canSave: Bool,
                            cancel: @escaping () -> Void, save: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if !error.isEmpty { formNote(error, .danger).textSelection(.enabled) }
            if model.needsReauth {
                LabeledInput(label: "Mật khẩu GitPulse", help: "Phiên đã hết hạn. App đăng nhập lại rồi lưu, không mất dữ liệu đang nhập.") {
                    PasswordInput(placeholder: "Mật khẩu", text: $ownerPassword)
                }
            }
            HStack(spacing: Space.s) {
                if submitting {
                    ProgressView().controlSize(.small)
                    Text("Đang lưu…").font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
                }
                Spacer()
                Button("Hủy", action: cancel).buttonStyle(.quiet).keyboardShortcut(.cancelAction).disabled(submitting)
                Button(saveTitle, action: save).keyboardShortcut(.defaultAction).buttonStyle(.primaryAction)
                    .disabled(submitting || model.busy || !canSave
                              || (model.needsReauth && ownerPassword.isEmpty && !model.hasSavedPassword))
            }
        }
        .padding(.horizontal, Space.page).padding(.vertical, Space.m)
        .background(AppPalette.canvas)
        .overlay(alignment: .top) { Hairline() }
    }
}
