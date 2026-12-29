import SwiftUI

extension AppView {
    var jobsPage: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= wideDetail
            PageBody(maxWidth: 1160) {
                if model.jobs.isEmpty {
                    if model.busy {
                        SectionGroup("Đang tải job") { ForEach(0..<4, id: \.self) { _ in SkeletonRow() } }
                    } else {
                        EmptyState(symbol: "checkmark.seal", title: "Chưa có job",
                                   message: "Tạo job Dry Run đầu tiên để kiểm tra rule và kết nối Bitbucket.") {
                            Button("Tạo job…") { newJob() }.buttonStyle(.primaryAction)
                        }
                        .padding(.top, 40)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                            Text("\(model.jobs.count) job").font(GPType.section).accessibilityAddTraits(.isHeader)
                            Text("Mỗi job dùng một Worker; Worker chạy lần lượt từng job.").foregroundStyle(AppPalette.inkMuted)
                        }
                        .padding(.bottom, Space.l)
                        ShareColumns(shares: jobShares(wide)) {
                            Text("Job")
                            Text("Worker và lịch")
                            if wide { Text("Tự merge") }
                            Text("Trạng thái")
                            Color.clear.frame(height: 1)
                        }
                        .font(GPType.meta).foregroundStyle(AppPalette.inkMuted).padding(.bottom, Space.s)
                        .accessibilityHidden(true)
                        Hairline()
                        ForEach(Array(model.jobs.enumerated()), id: \.element.id) { index, job in
                            if index > 0 { RowDivider(inset: 44) }
                            jobRow(job, wide: wide).entrance("jobs", index: index)
                        }
                        Hairline()
                    }
                }
                if model.jobs.contains(where: { $0.executionMode != "worker" }) {
                    Label("Job Server cũ cần chuyển sang Mac Worker và kiểm tra Dry Run trước khi bật lại.", systemImage: "info.circle")
                        .foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func jobShares(_ wide: Bool) -> [CGFloat] { wide ? [30, 18, 16, 13, 23] : [35, 22, 16, 27] }

    private func jobRow(_ job: Job, wide: Bool) -> some View {
        let runsHere = job.executionMode == "worker" && job.workerId == model.localWorkerId && !(job.accountId ?? "").isEmpty
        let branches = (job.rules.mergeTargetBranches ?? []).joined(separator: ", ")
        let merge = job.autoMergeOnSuccessfulBuild == true ? "Tự merge: \(branches.isEmpty ? "chưa chọn branch" : branches)" : ""
        return ShareColumns(shares: jobShares(wide)) {
            HStack(alignment: .top, spacing: Space.m) {
                IconTile(symbol: job.enabled ? "bolt.fill" : "pause.fill", tone: job.enabled ? .info : .neutral)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(job.name).font(GPType.row).fixedSize(horizontal: false, vertical: true)
                    Text("\(job.rules.repositories.count) repo").foregroundStyle(AppPalette.inkMuted)
                        .help(job.rules.repositories.joined(separator: "\n"))
                    if !wide, !merge.isEmpty { Text(merge).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true) }
                    if let description = job.description, !description.isEmpty {
                        Text(description).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).lineLimit(2).help(description)
                    }
                }
            }
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(model.workers.first { $0.id == job.workerId }?.name ?? "Chưa gán Worker").lineLimit(2)
                Text("Mỗi \(job.intervalSeconds) giây").foregroundStyle(AppPalette.inkMuted).monospacedDigit()
            }
            if wide { Text(merge.isEmpty ? "Không" : branches.isEmpty ? "Chưa chọn branch" : branches).foregroundStyle(AppPalette.inkMuted) }
            VStack(alignment: .leading, spacing: Space.xxs) {
                StateLabel(job.enabled ? "Đang bật" : "Tạm dừng", tone: job.enabled ? .success : .neutral,
                           symbol: job.enabled ? "checkmark.circle.fill" : "pause.circle.fill")
                if job.dryRun { StateLabel("Dry Run", tone: .warning, symbol: "eye") }
            }
            HStack(spacing: Space.s) {
                Spacer(minLength: 0)
                if runsHere {
                    Button(job.dryRun ? "Chạy thử" : "Chạy ngay") {
                        Task {
                            model.selectedWorkerId = job.workerId ?? ""
                            await model.runJob(job)
                            openRun(nil)
                        }
                    }
                } else {
                    Button("Thiết lập Mac…") { setUpOnThisMac(job) }
                }
                RowMenu(label: "Thao tác khác với \(job.name)") {
                    Button(job.enabled ? "Tạm dừng" : "Bật lại") { Task { await model.toggle(job) } }
                    Button("Sửa…") { edit(JobDraft(job)) }
                    Divider()
                    Button("Xóa…", role: .destructive) { jobToDelete = job }
                }
            }
        }
        .padding(.vertical, 14)
        .frame(minHeight: 72)
    }

    private func edit(_ draft: JobDraft, hint: String = "") {
        draftJob = draft
        jobError = hint
        ownerPassword = ""
        showingJob = true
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
                Section(draftJob.id == nil ? "Job mới" : "Sửa job") {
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
                }
                Section("Lịch chạy") {
                    Toggle("Bật lịch tự động", isOn: $draftJob.enabled)
                    Stepper("Chu kỳ: \(draftJob.intervalSeconds) giây", value: $draftJob.intervalSeconds, in: 10...86400, step: 5)
                    Toggle("Dry Run: chỉ mô phỏng, chưa approve thật", isOn: $draftJob.dryRun)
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
                            HStack {
                                if !accountSessionName.isEmpty {
                                    StateLabel("Phiên của \(accountSessionName)", tone: .success)
                                }
                                Button("Đăng nhập để tự điền…") { showingAccountLogin = true }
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
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).tint(AppPalette.switchOn)
            formFooter(error: accountError, submitting: accountSubmitting,
                       saveTitle: model.needsReauth ? "Đăng nhập và lưu" : "Lưu", canSave: canSaveAccount,
                       cancel: { showingAccount = false }, save: submitAccount)
        }
        .frame(width: 540, height: model.needsReauth ? 500 : 430)
        .background(AppPalette.canvas)
        .onAppear { accountSessionName = "" }
        .sheet(isPresented: $showingAccountLogin) {
            BitbucketLoginSheet(network: model.bitbucketLoginSession,
                                initial: draftAccount.id.map { .account($0) } ?? .newAccount) { session, identity, _ in
                draftAccount.cookie = session.cookie
                draftAccount.csrfToken = session.csrfToken
                if draftAccount.name.isEmpty { draftAccount.name = "Bitbucket - \(identity.displayName)" }
                accountSessionName = identity.displayName
                return nil
            }
        }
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
