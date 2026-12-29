import AppKit
import SwiftUI

private struct ServerEnvironment: Identifiable {
    let id: String
    let purpose: String
    var name: String { id.uppercased() }
    var identity: EnvironmentIdentity { EnvironmentIdentity(id) }
    var cluster: String { "msm-digifact-\(id)-ecs-cluster" }

    static let all = [
        ServerEnvironment(id: "dev", purpose: "Phát triển và thử nghiệm nội bộ"),
        ServerEnvironment(id: "qc", purpose: "Kiểm thử chất lượng"),
        ServerEnvironment(id: "uat", purpose: "Nghiệm thu tính năng"),
        ServerEnvironment(id: "demo", purpose: "Trình diễn cho đối tác và khách hàng")
    ]
}

extension AppView {
    var environmentsPage: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= wideDetail
            PageBody(spacing: Space.xl) {
                // What is missing comes first; once signed in, the servers do.
                if !model.hasValidPipelineAuth() { pipelineAccountSection }
                environmentCards
                if model.hasValidPipelineAuth() { pipelineAccountSection }
                let columns = wide ? AnyLayout(ShareColumns(shares: [58, 42], spacing: Space.xl, top: true))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xl))
                columns {
                    pipelineHistory
                    pipelineConsole
                }
            }
        }
        .modifier(EnvironmentAlerts(view: self))
    }

    private var pipelineHistory: some View {
        SectionGroup("Lịch sử trên máy này", inset: true) {
            if model.pipelineLogs.isEmpty {
                emptyLine("clock", "Khi bạn bật, tắt hoặc restart, kết quả và link pipeline sẽ hiện ở đây.")
            }
            LazyVStack(spacing: 0) {
                ForEach(model.pipelineLogs) { log in
                    if log.id != model.pipelineLogs.first?.id { RowDivider(inset: 48) }
                    pipelineLogRow(log).padding(.horizontal, Space.l)
                }
            }
        } trailing: {
            if !model.pipelineLogs.isEmpty {
                Button("Xóa lịch sử") { model.clearPipelineLogs() }
            }
        }
    }

    private var pipelineConsole: some View {
        SectionGroup("Nhật ký thực thi", inset: true) {
            if model.pipelineConsoleLogs.isEmpty {
                emptyLine("terminal", "Chưa gửi lệnh nào.")
            } else {
                LogText(lines: model.pipelineConsoleLogs, empty: "").padding(Space.l)
            }
        } trailing: {
            if !model.pipelineConsoleLogs.isEmpty {
                Button("Xóa nhật ký") { model.pipelineConsoleLogs.removeAll() }
            }
        }
    }

    private func emptyLine(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: Space.m) {
            ToneTile(symbol: symbol, tone: .neutral)
            Text(text).font(GPType.body).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.l)
    }

    // MARK: Account

    private var pipelineAccountSection: some View {
        let ready = model.hasValidPipelineAuth()
        return SectionGroup("Tài khoản chạy pipeline", inset: true) {
            FitLine(minLeading: 420) {
                HStack(spacing: Space.l) {
                    let chosen = model.accounts.first { $0.id == model.pipelineConfig.selectedAccountId }
                    let none = model.accounts.isEmpty ? "Chưa có tài khoản" : "Chọn tài khoản"
                    ChoiceMenu(label: "Tài khoản", value: chosen.map { "\($0.name) (\($0.username ?? "Session/OAuth"))" } ?? none,
                               selection: Binding(get: { model.pipelineConfig.selectedAccountId },
                                                  set: { model.selectAccountAndAutofill($0) })) {
                        Text(none).tag("")
                        ForEach(model.accounts) { Text("\($0.name) (\($0.username ?? "Session/OAuth"))").tag($0.id) }
                    }
                    .disabled(model.accounts.isEmpty)
                    ChoiceMenu(label: "Branch", value: "Branch: \(model.pipelineConfig.branch)",
                               selection: Binding(get: { model.pipelineConfig.branch }, set: { branch in
                        model.pipelineConfig.branch = branch
                        model.savePipelineConfig(model.pipelineConfig)
                    })) {
                        ForEach(pipelineBranches, id: \.self) { Text($0).tag($0) }
                    }
                    .fixedSize()
                }
                StateLabel(ready ? "Sẵn sàng" : "Cần đăng nhập", tone: ready ? .success : .warning, emphasis: true)
            }
            .padding(Space.l)
            Hairline()
            HStack(spacing: Space.s) {
                // The one filled button only while signing in is what is missing.
                Button(model.bitbucketConnecting ? "Đang kết nối lại…" : "Kết nối lại Bitbucket") { model.reconnectBitbucket() }
                    .buttonStyle(ActionButtonStyle(prominent: !ready)).disabled(model.bitbucketConnecting)
                Button { Task { await model.testPipelineConnection(config: model.pipelineConfig) } } label: {
                    HStack(spacing: 6) {
                        if model.pipelineTesting { ProgressView().controlSize(.mini) }
                        Text("Kiểm tra kết nối")
                    }
                }
                .disabled(model.pipelineTesting)
                Spacer()
                RowMenu(label: "Thao tác khác với pipeline") {
                    Button("Đăng nhập lại từ đầu…") { model.signInBitbucket() }
                    Button("Dán Cookie từ Clipboard") { model.pasteBitbucketSession() }
                    Button("Cấu hình nâng cao…") {
                        draftPipelineConfig = model.pipelineConfig
                        showingPipelineConfig = true
                    }
                    Button("Mở Pipelines trên Bitbucket") {
                        let repo = model.pipelineConfig.repository.isEmpty ? "msm-software/digifact-utilities" : model.pipelineConfig.repository
                        if let url = URL(string: "https://bitbucket.org/\(repo)/pipelines") { NSWorkspace.shared.open(url) }
                    }
                }
            }
            .padding(.horizontal, Space.l).padding(.vertical, Space.m)
            let messages = [model.pipelineStatusMessage, model.pipelineTestMessage].filter { !$0.isEmpty }
            if !messages.isEmpty {
                VStack(alignment: .leading, spacing: Space.s) {
                    ForEach(messages, id: \.self) { formNote($0, pipelineTone($0)).textSelection(.enabled) }
                }
                .padding(.horizontal, Space.l).padding(.bottom, Space.m)
            }
        }
    }

    /// The saved branch may have been typed in the advanced sheet.
    private var pipelineBranches: [String] {
        let known = ["devops", "main", "scheduled"]
        let current = model.pipelineConfig.branch
        return known.contains(current) ? known : known + [current]
    }

    private func pipelineTone(_ text: String) -> Tone {
        let failures = ["thất bại", "Thiếu", "Lỗi", "lỗi", "Không", "chưa", "Chưa"]
        return failures.contains { text.contains($0) } ? .danger : .success
    }

    /// What the last command returned. It does not say that a server is running.
    @ViewBuilder private var pipelineFeedback: some View {
        if model.pipelineBusy {
            HStack(spacing: Space.m) {
                ProgressView().controlSize(.small)
                Text("Đang gửi yêu cầu lên Bitbucket…").font(GPType.body)
            }
            .frame(minHeight: 44)
        } else if let last = model.lastTriggeredLog {
            InlineNotice(tone: last.status == "SUCCESS" ? .success : .danger, title: last.message,
                         message: "Lần gửi lệnh gần nhất\(last.buildNumber.map { " · Build #\($0)" } ?? "") · \(displayDate(last.timestamp))") {
                if let link = last.pipelineUrl, let url = URL(string: link) {
                    Button("Xem pipeline") { NSWorkspace.shared.open(url) }
                }
            }
            .padding(.vertical, Space.s)
        }
    }

    // MARK: Environments

    private var environmentCards: some View {
        SectionGroup("Môi trường", detail: "Phạm vi chỉ áp dụng cho Bật và Tắt. Restart có danh sách dịch vụ riêng.") {
            pipelineFeedback
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.l, alignment: .top), count: 2),
                      spacing: Space.l) {
                ForEach(Array(ServerEnvironment.all.enumerated()), id: \.element.id) { index, environment in
                    environmentCard(environment).entrance("environments", index: index)
                }
            }
        }
    }

    private func environmentCard(_ environment: ServerEnvironment) -> some View {
        let env = environment.id
        let scope = selectedEnvScopes[env] ?? "All"
        let last = model.pipelineLogs.first { $0.env.lowercased() == env }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: Space.m) {
                EnvironmentTile(identity: environment.identity, size: 40)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(environment.name).font(GPType.inspector).accessibilityAddTraits(.isHeader)
                    Text(environment.purpose).font(GPType.body).foregroundStyle(AppPalette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Space.s)
                ChoiceMenu(label: "Phạm vi \(environment.name)", value: scope == "All" ? "Tất cả" : scope,
                           selection: Binding(get: { scope }, set: { selectedEnvScopes[env] = $0 })) {
                    Text("Tất cả").tag("All")
                    Text("Database").tag("Database")
                }
                .fixedSize()
                .help("Phạm vi: tất cả dịch vụ hoặc chỉ Database")
            }
            .padding(Space.l)
            .help(environment.cluster)
            // The app only knows what it sent, so this is the last command, not the server's state.
            HStack(spacing: Space.s) {
                if let last {
                    let tone = pipelineLogTone(last)
                    ToneTile(symbol: last.status == "PENDING" ? "clock" : tone.symbol, tone: tone, size: 16)
                    Text("Lệnh gần nhất: \(pipelineActionName(last.action)) · \(relativeDate(last.timestamp))").lineLimit(1)
                        .help("\(last.message) · \(displayDate(last.timestamp))")
                } else {
                    ToneTile(symbol: "clock", tone: .neutral, size: 16)
                    Text("Chưa gửi lệnh nào từ máy này")
                }
                Spacer(minLength: 0)
            }
            .font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
            .padding(.horizontal, Space.l).padding(.bottom, Space.m)
            Hairline()
            HStack(spacing: Space.s) {
                Button { authorized { Task { await model.triggerEnvironmentPipeline(env: env, action: "start", services: scope) } } }
                    label: { Label("Bật", systemImage: "play.fill") }
                    .accessibilityLabel("Bật server \(environment.name)")
                restartMenu(environment)
                Spacer(minLength: Space.m)
                Button(role: .destructive) {
                    authorized {
                        serverActionToConfirm = ServerActionConfirmation(
                            env: env, action: "stop", services: scope, serviceName: nil, title: "Tắt server \(environment.name)",
                            message: "Bạn có chắc chắn muốn TẮT \(scope == "All" ? "tất cả dịch vụ" : "Database") trên môi trường \(environment.name) (\(environment.cluster)) không?")
                    }
                } label: { Label("Tắt…", systemImage: "stop.fill") }
                    .accessibilityLabel("Tắt server \(environment.name)")
            }
            .disabled(model.pipelineBusy)
            .padding(.horizontal, Space.l).padding(.vertical, Space.m)
        }
        .insetSurface()
    }

    private func pipelineActionName(_ action: String) -> String {
        ["start": "Bật", "stop": "Tắt", "restart-all": "Restart tất cả", "restart-service": "Restart"][action] ?? action
    }

    private func pipelineLogTone(_ log: PipelineTriggerLog) -> Tone {
        log.status == "SUCCESS" ? .success : log.status == "FAILED" ? .danger : .warning
    }

    private func restartMenu(_ environment: ServerEnvironment) -> some View {
        let env = environment.id
        return Menu {
            Button("Tất cả dịch vụ…") {
                authorized {
                    serverActionToConfirm = ServerActionConfirmation(
                        env: env, action: "restart-all", services: "All", serviceName: nil,
                        title: "Restart tất cả services \(environment.name)",
                        message: "Khởi động lại toàn bộ ECS services trên môi trường \(environment.name)?")
                }
            }
            Divider()
            ForEach(kAvailableServices, id: \.self) { service in
                Button("\(service)…") {
                    authorized {
                        serverActionToConfirm = ServerActionConfirmation(
                            env: env, action: "restart-service", services: service, serviceName: service,
                            title: "Restart \(service)",
                            message: "Khởi động lại dịch vụ \(service) trên môi trường \(environment.name)?")
                    }
                }
            }
        } label: { MenuLabel("Restart") }
        .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Restart \(environment.name)")
    }

    private func authorized(_ action: () -> Void) {
        if model.hasValidPipelineAuth() { action() } else { missingCredentialAlert = true }
    }

    private func pipelineLogRow(_ log: PipelineTriggerLog) -> some View {
        let action = pipelineActionName(log.action)
        let tone = pipelineLogTone(log)
        return ActivityRow(symbol: log.status == "PENDING" ? "clock" : tone.symbol, tone: tone,
                           title: "\(log.env.uppercased()) · \(action) · \(log.services)\(log.buildNumber.map { " · #\($0)" } ?? "")",
                           metadata: log.message) {
            Text(displayDate(log.timestamp)).font(GPType.meta).monospacedDigit().foregroundStyle(AppPalette.inkMuted).fixedSize()
            if let link = log.pipelineUrl, let url = URL(string: link) {
                Button("Mở") { NSWorkspace.shared.open(url) }.controlSize(.small)
            }
        }
        .textSelection(.enabled)
    }

    // MARK: Advanced configuration

    var pipelineConfigSheet: some View {
        VStack(spacing: 0) {
            Form {
                Section("Cấu hình Bitbucket Pipelines") {
                    TextField("Repository", text: $draftPipelineConfig.repository, prompt: Text("msm-software/digifact-utilities"))
                    TextField("Branch", text: $draftPipelineConfig.branch, prompt: Text("main"))
                }
                Section {
                    Picker("Xác thực bằng", selection: $draftPipelineConfig.authType) {
                        Text("Cookie và CSRF").tag("session")
                        Text("App password hoặc token").tag("token")
                        Text("Tài khoản trong app").tag("account")
                    }
                    switch draftPipelineConfig.authType {
                    case "session":
                        TextField("CSRF token", text: $draftPipelineConfig.csrfToken, prompt: Text("x-csrftoken"))
                        SecureField("Cookie", text: $draftPipelineConfig.cookie, prompt: Text("bb_session=…; cloud.session.token=…"))
                    case "token":
                        TextField("Atlassian username", text: $draftPipelineConfig.username)
                        SecureField("App password hoặc token", text: $draftPipelineConfig.token)
                    default:
                        Picker("Tài khoản", selection: $draftPipelineConfig.selectedAccountId) {
                            Text("Chọn tài khoản").tag("")
                            ForEach(model.accounts) { Text("\($0.name) (\($0.username ?? "Token"))").tag($0.id) }
                        }
                    }
                } footer: {
                    if draftPipelineConfig.authType == "session" {
                        Text("Lấy từ phiên trình duyệt, trong tab Network.")
                    } else if draftPipelineConfig.authType == "token" {
                        Text("Tạo App password trong Personal Bitbucket settings với quyền Pipelines: Write.")
                    }
                }
                if !model.pipelineTestMessage.isEmpty {
                    formNote(model.pipelineTestMessage, pipelineTone(model.pipelineTestMessage))
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)
            HStack(spacing: Space.s) {
                Button("Kiểm tra kết nối") {
                    Task { await model.testPipelineConnection(config: model.resolvingAccountCredentials(draftPipelineConfig)) }
                }
                .disabled(model.pipelineTesting)
                if model.pipelineTesting { ProgressView().controlSize(.small) }
                Spacer()
                Button("Hủy") { showingPipelineConfig = false }.keyboardShortcut(.cancelAction)
                Button("Lưu") {
                    model.applyPipelineDraft(draftPipelineConfig)
                    showingPipelineConfig = false
                }
                .keyboardShortcut(.defaultAction).buttonStyle(.primaryAction)
            }
            .padding(.horizontal, Space.page).padding(.vertical, Space.m)
            .background(AppPalette.canvas).overlay(alignment: .top) { Hairline() }
        }
        .buttonStyle(.quiet)
        .frame(width: 560, height: 440)
        .background(AppPalette.canvas)
    }
}

private struct EnvironmentAlerts: ViewModifier {
    let view: AppView
    private var model: AppModel { view.model }

    func body(content: Content) -> some View {
        content
            .alert(view.serverActionToConfirm?.title ?? "Xác nhận thao tác Server",
                   isPresented: Binding(get: { view.serverActionToConfirm != nil },
                                        set: { if !$0 { view.serverActionToConfirm = nil } }),
                   presenting: view.serverActionToConfirm) { action in
                Button(action.title, role: action.action == "stop" ? .destructive : nil) { run(action) }
                Button("Hủy", role: .cancel) {}
            } message: { Text($0.message) }
            .alert("Chưa thiết lập xác thực Bitbucket", isPresented: view.$missingCredentialAlert) {
                Button("Kết nối Bitbucket") { model.reconnectBitbucket() }
                Button("Dán từ Clipboard") { model.pasteBitbucketSession() }
                Button("Đóng", role: .cancel) {}
            } message: {
                Text("Tài khoản chưa có phiên đăng nhập hoặc token. Kết nối Bitbucket hoặc dán Cookie trước khi bật, tắt hay restart server.")
            }
            .alert(model.executionAlertResult?.title ?? "Kết quả Pipeline",
                   isPresented: Binding(get: { model.executionAlertResult != nil },
                                        set: { if !$0 { model.executionAlertResult = nil } }),
                   presenting: model.executionAlertResult) { result in
                if let link = result.url, let url = URL(string: link) {
                    Button("Mở xem trên Bitbucket") { NSWorkspace.shared.open(url) }
                }
                Button("Đóng", role: .cancel) {}
            } message: { Text($0.message) }
    }

    private func run(_ action: ServerActionConfirmation) {
        Task {
            switch action.action {
            case "start", "stop":
                await model.triggerEnvironmentPipeline(env: action.env, action: action.action, services: action.services)
            case "restart-all":
                await model.triggerRestartAllServices(env: action.env)
            case "restart-service":
                if let service = action.serviceName { await model.triggerRestartOneService(env: action.env, service: service) }
            default: break
            }
        }
    }
}
