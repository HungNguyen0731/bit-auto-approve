import AppKit
import Combine
import SwiftUI

enum AppPage: String, Hashable, CaseIterable {
    case overview, commits, unfinishedPRs, jobs, runs, queue, environments, git, teams, settings, townBoard

    var title: String {
        switch self {
        case .overview: return "Tổng quan"
        case .commits: return "Nhánh vừa commit"
        case .unfinishedPRs: return "PR chưa xong"
        case .jobs: return "Tự động duyệt"
        case .runs: return "Lịch sử chạy"
        case .queue: return "Hàng đợi"
        case .environments: return "Môi trường"
        case .git: return "Git"
        case .teams: return "Teams & Jira"
        case .settings: return "Cài đặt"
        case .townBoard: return "Town Board"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .commits: return "point.topleft.down.to.point.bottomright.curvepath"
        case .unfinishedPRs: return "arrow.triangle.pull"
        case .jobs: return "checkmark.seal"
        case .runs: return "clock.arrow.circlepath"
        case .queue: return "tray.full"
        case .environments: return "server.rack"
        case .git: return "arrow.triangle.branch"
        case .teams: return "bubble.left.and.bubble.right"
        case .settings: return "gearshape"
        case .townBoard: return "map"
        }
    }

    var summary: String {
        switch self {
        case .commits: return "Mỗi nhánh bạn vừa commit là một dòng; chọn nhánh đích rồi tạo PR."
        case .unfinishedPRs: return "PR tạo từ app còn build lỗi, tạm dừng hoặc đang chờ."
        case .jobs: return "Job tự tìm và duyệt PR đúng rule, chạy trên Worker của bạn."
        case .runs: return "Kết quả từng lượt Worker đã chạy."
        case .queue: return "Chạy tiếp pipeline của các PR đang chờ, theo thứ tự."
        case .environments: return "Bật, tắt và restart server qua Bitbucket Pipelines."
        case .teams: return "Báo PR lên Teams và cập nhật Jira."
        case .settings: return "Tài khoản, Worker, VPN và phiên bản ứng dụng."
        default: return ""
        }
    }

    static let sections: [(title: String, pages: [AppPage])] = [
        ("Workspace", [.overview, .commits, .unfinishedPRs, .jobs, .runs]),
        ("Triển khai", [.queue, .environments]),
        ("Tích hợp và công cụ", [.git, .teams])
    ]

    /// Group of the page, spoken with its title.
    var section: String {
        self == .townBoard ? AppPage.settings.title : Self.sections.first { $0.pages.contains(self) }?.title ?? ""
    }

    /// ⌘1–⌘9 in sidebar order; Settings keeps the system's ⌘,.
    var shortcut: Character? {
        if self == .settings { return "," }
        return Self.sections.flatMap(\.pages).firstIndex(of: self).map { Character("\($0 + 1)") }
    }
}

/// Light, dark or whatever the Mac uses. Set on the app, so sheets and menus follow too.
enum AppAppearance: String, CaseIterable {
    case system, light, dark

    static let key = "appAppearance"

    var title: String {
        switch self {
        case .system: return "Theo macOS"
        case .light: return "Sáng"
        case .dark: return "Tối"
        }
    }

    @MainActor func apply() {
        NSApp.appearance = self == .system ? nil : NSAppearance(named: self == .dark ? .darkAqua : .aqua)
    }
}

struct AppView: View {
    @StateObject var model = AppModel()
    @StateObject var gitModel = GitManagerModel()
    @StateObject var inbox = CommitInbox()
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State var page = AppPage.overview
    @State var draftAccount = AccountDraft()
    @State var draftJob = JobDraft()
    @State var showingAccount = false
    @State var showingJob = false
    @State var accountError = ""
    @State var jobError = ""
    @State var accountSubmitting = false
    @State var jobSubmitting = false
    @State var ownerPassword = ""
    @State var accountToDelete: Account?
    @State var jobToDelete: Job?
    @State var runToCancel: WorkerRun?
    @State var confirmingLogout = false
    @State var selectedRunId: String?
    @State var runFilter = "Tất cả"
    /// Set only when the user clears the selection; otherwise the first visible run is shown.
    @State var runDeselected = false
    @State var showingPipelineConfig = false
    @State var draftPipelineConfig = PipelineConfig()
    @State var draftTeamsConfig = TeamsNotificationConfig()
    @State var teamsDraftLoaded = false
    @State var teamsSection = TeamsSection.watch
    @State var jiraTestIssue = ""
    @State var serverActionToConfirm: ServerActionConfirmation?
    @State var selectedEnvScopes: [String: String] = ["dev": "All", "qc": "All", "uat": "All", "demo": "All"]
    @State var selectedEnvRestartService: [String: String] = ["dev": "core-fe", "qc": "core-fe", "uat": "core-fe", "demo": "core-fe"]
    @State var missingCredentialAlert = false
    @State var showingServerAddress = false
    @State var showingCommands = false
    @AppStorage("sidebarHidden") var sidebarHidden = false
    /// Too narrow for both columns. The sidebar then hides by itself and comes back with the width.
    @State private var narrow = false
    @State private var openedWhileNarrow = false
    @AppStorage(AppAppearance.key) var appearance = AppAppearance.system

    var body: some View {
        // The sheets below read these through this view. Unless its own body does too, a form first opens
        // with the state from before it was filled: wrong title, and a save button that stays disabled.
        let _ = (draftJob, draftAccount, draftPipelineConfig)
        let _ = (jobError, accountError, jobSubmitting, accountSubmitting, ownerPassword)
        root
            .frame(minWidth: 940, minHeight: 620)
            .background(AppPalette.ground)
            .overlay { commandPalette }
            .background { if signedIn { shortcuts } }
            .font(GPType.body)
            .foregroundStyle(AppPalette.ink, AppPalette.inkMuted, AppPalette.inkFaint)
            .animation(Motion.page, value: signedIn)
            .modifier(AppSheets(app: self))
            .modifier(UpdateSheetHost(center: model.updates) { model.restartRisks + (gitModel.busy ? ["Git đang chạy một lệnh"] : []) })
            .modifier(AppBackgroundWork(model: model, gitModel: gitModel, inbox: inbox, page: page))
            .buttonStyle(.quiet)
            .onGeometryChange(for: Bool.self) { $0.size.width < 1060 } action: { narrow = $0; openedWhileNarrow = false }
            .onAppear { if appearance != .system { appearance.apply() } }
            .onChange(of: appearance) { appearance.apply() }
            .onReceive(CommitNotifier.shared.$opened) { opened in
                guard opened != nil else { return }
                CommitNotifier.shared.opened = nil
                open(.commits)
            }
    }

    private var signedIn: Bool { model.authenticated || model.restoring }

    @ViewBuilder private var root: some View {
        if signedIn {
            NavigationSplitView(columnVisibility: columns) {
                AppSidebar(app: self, updates: model.updates)
                    .navigationSplitViewColumnWidth(min: 200, ideal: 232, max: 280)
            } detail: {
                detail.background(AppPalette.canvas)
                    .navigationTitle(model.bitbucketLogin == nil ? page.title : "Đăng nhập Bitbucket")
                    .navigationSubtitle(subtitle)
                    .toolbar { toolbar }
            }
            .transition(.opacity)
        } else {
            LoginView(model: model, showingServerAddress: $showingServerAddress)
                .ignoresSafeArea(.container, edges: .top)
                .navigationTitle("GitPulse")
                .toolbar(removing: .title)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .transition(.opacity)
        }
    }

    var sidebarVisible: Bool { narrow ? openedWhileNarrow : !sidebarHidden }

    private var columns: Binding<NavigationSplitViewVisibility> {
        Binding(get: { sidebarVisible ? .all : .detailOnly }, set: { setSidebar($0 != .detailOnly) })
    }

    private func setSidebar(_ visible: Bool) {
        if narrow { openedWhileNarrow = visible } else { sidebarHidden = !visible }
    }

    /// One owner for the shortcuts, so they work with the sidebar shown or hidden.
    private var shortcuts: some View {
        Group {
            Button("Tìm nhanh", action: toggleCommands).keyboardShortcut("k")
            Button("Ẩn hoặc hiện thanh bên") { withAnimation(reduceMotion ? nil : Motion.sidebar) { setSidebar(!sidebarVisible) } }
                .keyboardShortcut("s", modifiers: [.command, .control])
            ForEach(AppPage.sections.flatMap(\.pages) + [.settings], id: \.self) { item in
                if let key = item.shortcut { Button(item.title) { open(item) }.keyboardShortcut(KeyEquivalent(key), modifiers: .command) }
            }
        }
        .buttonStyle(.plain).opacity(0).accessibilityHidden(true)
    }

    // MARK: Commands

    @ViewBuilder private var commandPalette: some View {
        if showingCommands, model.authenticated || model.restoring {
            CommandPalette(commands: commands) { withAnimation(Motion.paletteOut) { showingCommands = false } }
                .transition(.asymmetric(insertion: .identity, removal: .opacity))
        }
    }

    func toggleCommands() {
        withAnimation(Motion.paletteOut) { showingCommands.toggle() }
    }

    private var commands: [AppCommand] {
        var list = (AppPage.sections.flatMap(\.pages) + [.settings]).map { item in
            AppCommand(title: item.title, group: "Đi tới", symbol: item.symbol,
                       keys: item.shortcut.map { "⌘\($0)" } ?? "") { open(item) }
        }
        list.append(AppCommand(title: "Town Board", group: "Đi tới", symbol: AppPage.townBoard.symbol) { open(.townBoard) })
        list.append(AppCommand(title: "Làm mới dữ liệu", group: "Thao tác", symbol: "arrow.clockwise", keys: "⌘R") { refreshPage() })
        list.append(AppCommand(title: "Tạo job duyệt PR", group: "Thao tác", symbol: "plus") { newJob() })
        list.append(AppCommand(title: "Thêm account Bitbucket", group: "Thao tác", symbol: "person.badge.plus") { model.signInBitbucket(forPipeline: false) })
        list.append(AppCommand(title: "Kết nối lại Bitbucket", group: "Thao tác", symbol: "key") { model.reconnectBitbucket() })
        list.append(AppCommand(title: "Đăng nhập lại Bitbucket từ đầu", group: "Thao tác", symbol: "person.badge.key") { model.signInBitbucket() })
        list.append(AppCommand(title: "Kiểm tra cập nhật", group: "Thao tác", symbol: "arrow.down.circle") {
            model.updates.presenting = true
            model.updates.perform(.check)
        })
        for option in AppAppearance.allCases where option != appearance {
            list.append(AppCommand(title: "Giao diện: \(option.title)", group: "Thao tác", symbol: "circle.lefthalf.filled") {
                appearance = option
            })
        }
        return list
    }

    // MARK: Navigation

    func open(_ item: AppPage) {
        model.closeBitbucketLogin()
        page = item
    }

    /// Opens one exact run. A filter that would hide it is cleared.
    func openRun(_ id: String?) {
        runFilter = "Tất cả"
        runDeselected = false
        selectedRunId = id
        open(.runs)
    }

    var connectionTone: Tone {
        if model.needsReauth { return .danger }
        return model.restoring || !model.connectionIssue.isEmpty ? .warning : .success
    }

    var connectionText: String {
        if model.needsReauth { return "Cần đăng nhập lại" }
        if model.restoring { return model.connectionIssue.isEmpty ? "Đang kết nối…" : "Đang thử lại…" }
        return model.connectionIssue.isEmpty ? "Đã kết nối" : "Mất kết nối"
    }

    // MARK: Detail

    private var detail: some View {
        VStack(spacing: 0) {
            sessionNotice
            ZStack(alignment: .top) {
                if model.restoring { loadingPage }
                else if let login = model.bitbucketLogin { BitbucketLoginPage(login: login).transition(.opacity) }
                else { selectedPage.id(page).pageRise() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(Motion.fade, value: model.bitbucketLogin == nil)
        }
        // Zero minimums: a wrapping notice reports a huge height at zero width, which made the split view outgrow the window.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .overlay(alignment: .bottom) { toast }
    }

    private var subtitle: String {
        if model.bitbucketLogin != nil { return "Đăng nhập xong app tự lưu và quay lại" }
        return [page.section == page.title ? "" : page.section, refreshedText].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if let login = model.bitbucketLogin {
            ToolbarItem(placement: .navigation) {
                Button { if login.popupOpen { login.closePopup() } else { model.closeBitbucketLogin() } } label: {
                    Label("Quay lại", systemImage: "chevron.left")
                }
                .buttonStyle(.automatic).help("Quay lại \(page.title)")
            }
        } else if page == .townBoard {
            ToolbarItem(placement: .navigation) {
                Button { open(.settings) } label: { Label("Quay lại Cài đặt", systemImage: "chevron.left") }
                    .buttonStyle(.automatic).help("Quay lại Cài đặt")
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if !sidebarVisible {
                Button(action: toggleCommands) { Label("Tìm nhanh", systemImage: "magnifyingglass") }
                    .buttonStyle(.automatic).help("Tìm nhanh trang và thao tác (⌘K)")
            }
            if page != .git, model.bitbucketLogin == nil {
                Button { refreshPage() } label: {
                    if pageLoading { ProgressView().controlSize(.small).accessibilityLabel("Đang làm mới") } else {
                        Label("Làm mới", systemImage: "arrow.clockwise")
                    }
                }
                .buttonStyle(.automatic).help("Làm mới (⌘R)")
                .keyboardShortcut("r", modifiers: .command)
                .disabled(pageLoading || model.restoring || model.needsReauth)
            }
            if createInToolbar {
                Button { newJob() } label: { Label("Tạo job", systemImage: "plus").labelStyle(.titleAndIcon) }
                    .buttonStyle(.borderedProminent).tint(AppPalette.accentFill).help("Tạo job tự động duyệt PR")
            }
        }
    }

    /// An empty page offers the same action in its body instead.
    private var createInToolbar: Bool {
        guard !model.restoring, model.bitbucketLogin == nil else { return false }
        return page == .overview && !model.runs.isEmpty || page == .jobs && !model.jobs.isEmpty
    }

    var refreshedText: String {
        guard page != .git, page != .commits, page != .settings, let date = model.lastRefreshAt else { return "" }
        return "Cập nhật lúc " + clockTime(date)
    }

    private var pageLoading: Bool {
        switch page {
        case .commits: return inbox.reading
        case .unfinishedPRs: return model.prsLoading
        case .runs: return model.historyLoading
        case .teams: return model.teamsBusy
        default: return model.busy
        }
    }

    func refreshPage(_ item: AppPage? = nil) {
        let page = item ?? page
        Task {
            switch page {
            case .commits: await inbox.refreshOpen(model, force: true)
            case .unfinishedPRs: await model.fetchUnsuccessfulPRs()
            case .runs: await model.refreshHistory()
            case .settings:
                await model.refresh()
                await model.checkVpnHealth()
            default:
                await model.refresh()
                if page == .overview { await model.fetchUnsuccessfulPRs() }
            }
        }
    }

    @ViewBuilder private var selectedPage: some View {
        switch page {
        case .overview: overviewPage
        case .commits:
            CommitInboxView(inbox: inbox, model: model, watching: !gitModel.repositories.isEmpty) { path in
                if let path { gitModel.openTab(path) }
                open(.git)
            }
        case .unfinishedPRs: UnsuccessfulPRsView(model: model) { open(.git) }
        case .jobs: jobsPage
        case .runs: runsPage
        case .queue: DeploymentQueueView(model: model) { model.reconnectBitbucket() }
        case .environments: environmentsPage
        case .git: GitManagerView(model: gitModel, appModel: model)
        case .teams: teamsPage
        case .settings: settingsPage
        case .townBoard: townBoardPage
        }
    }

    private var loadingPage: some View {
        PageBody {
            if !model.connectionIssue.isEmpty {
                InlineNotice(tone: .warning, title: "Chưa kết nối được server, app đang tự thử lại",
                             message: model.connectionIssue) {
                    Button("Dùng mật khẩu khác") { model.showLoginForm() }
                }
            }
            SectionGroup("Đang tải dữ liệu") {
                ForEach(0..<5, id: \.self) { index in
                    if index > 0 { RowDivider(inset: 30) }
                    SkeletonRow()
                }
            }
        }
    }

    @ViewBuilder private var sessionNotice: some View {
        if model.needsReauth {
            ReauthNotice(model: model)
                .padding([.horizontal, .top], Space.page)
                .transition(.opacity)
        } else if model.authenticated, !model.connectionIssue.isEmpty {
            InlineNotice(tone: .warning, title: "Đang hiển thị dữ liệu cũ, app sẽ tự thử lại",
                         message: model.connectionIssue) {
                Button("Thử ngay") { Task { await model.refresh() } }.disabled(model.busy)
            }
            .padding([.horizontal, .top], Space.page)
            .transition(.opacity)
        }
    }

    private var toast: some View {
        Group {
            if !model.message.isEmpty, !model.needsReauth || model.messageIsError {
                Toast(text: model.message, tone: model.messageIsError ? .danger : .success,
                      busy: model.busy && !model.messageIsError) { model.message = "" }
                    .padding(Space.xl)
                    .transition(.asymmetric(insertion: .opacity.animation(Motion.toastIn), removal: .opacity.animation(Motion.toastOut)))
                    .task(id: "\(model.message)|\(model.busy)|\(model.messageIsError)") {
                        AccessibilityNotification.Announcement(model.message).post()
                        // Errors wait for the user; work in progress waits for its result.
                        guard !model.messageIsError, !model.busy else { return }
                        try? await Task.sleep(for: .seconds(4))
                        if !Task.isCancelled { model.message = "" }
                    }
            }
        }
        .animation(Motion.toastIn, value: model.message.isEmpty)
    }

    // MARK: Shared helpers

    func newJob() {
        draftJob = JobDraft()
        draftJob.workerId = model.localWorkerId ?? ""
        jobError = ""
        ownerPassword = ""
        showingJob = true
    }

    func newAccount() {
        draftAccount = AccountDraft()
        accountError = ""
        ownerPassword = ""
        showingAccount = true
    }
}

func displayDate(_ value: String) -> String {
    guard let date = parsedDate(value) else { return value }
    return date.formatted(Date.FormatStyle(date: .abbreviated, time: .standard, locale: Locale(identifier: "vi_VN")))
}

/// Dates and times follow the language of the app, not of the Mac.
func clockTime(_ date: Date, seconds: Bool = false) -> String {
    date.formatted(Date.FormatStyle(date: .omitted, time: seconds ? .standard : .shortened, locale: Locale(identifier: "vi_VN")))
}

/// "5 phút trước"; the exact time belongs in a tooltip or the details.
func relativeDate(_ value: String) -> String {
    guard let date = parsedDate(value) else { return value }
    if Date().timeIntervalSince(date) < 60 { return "Vừa xong" }
    return relativeFormatter.localizedString(for: date, relativeTo: Date())
}
private let relativeFormatter: RelativeDateTimeFormatter = {
    let formatter = RelativeDateTimeFormatter()
    formatter.locale = Locale(identifier: "vi_VN")
    return formatter
}()

/// Kept: the Overview chart reads many dates each time the view updates.
private let isoFormatters: [ISO8601DateFormatter] = {
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return [fractional, ISO8601DateFormatter()]
}()

func parsedDate(_ value: String) -> Date? {
    if let known = parsedDates.object(forKey: value as NSString) { return known as Date }
    guard let date = isoFormatters.lazy.compactMap({ $0.date(from: value) }).first else { return nil }
    parsedDates.setObject(date as NSDate, forKey: value as NSString)
    return date
}
private let parsedDates: NSCache<NSString, NSDate> = {
    let cache = NSCache<NSString, NSDate>()
    cache.countLimit = 2000
    return cache
}()

func runTone(_ status: String) -> Tone {
    switch status {
    case "COMPLETED": return .success
    case "FAILED": return .danger
    case "LEASED", "RUNNING": return .info
    case "RETRYABLE": return .warning
    default: return .neutral
    }
}

func runSymbol(_ status: String) -> String {
    switch status {
    case "COMPLETED": return "checkmark.circle.fill"
    case "FAILED": return "xmark.circle.fill"
    case "LEASED", "RUNNING": return "play.circle.fill"
    default: return "clock.fill"
    }
}

func runLabel(_ status: String) -> String {
    switch status {
    case "COMPLETED": return "Hoàn tất"
    case "FAILED": return "Thất bại"
    case "QUEUED": return "Đang chờ"
    case "LEASED", "RUNNING": return "Đang chạy"
    case "RETRYABLE": return "Chờ kết nối"
    default: return status
    }
}

/// Sheets and confirmations that any page can raise.
private struct AppSheets: ViewModifier {
    let app: AppView

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: app.$showingAccount) { app.accountForm }
            .sheet(isPresented: app.$showingJob) { app.jobForm }
            .sheet(isPresented: app.$showingPipelineConfig) { app.pipelineConfigSheet }
            .confirmationDialog("Xóa Bitbucket account?", isPresented: present(app.$accountToDelete),
                                presenting: app.accountToDelete) { account in
                Button("Xóa account", role: .destructive) { Task { await app.model.deleteAccount(account.id) } }
                Button("Hủy", role: .cancel) {}
            } message: { _ in Text("Không thể khôi phục token đã xóa. Account đang được job sử dụng sẽ không bị xóa.") }
            .confirmationDialog("Xóa job?", isPresented: present(app.$jobToDelete), presenting: app.jobToDelete) { job in
                Button("Xóa job", role: .destructive) { Task { await app.model.deleteJob(job) } }
                Button("Hủy", role: .cancel) {}
            } message: { _ in Text("Nếu job còn lượt đang chạy, hãy Restart Worker rồi hủy lượt treo trong Lịch sử chạy trước. Xóa job không thể hoàn tác.") }
            .confirmationDialog("Hủy lượt chạy bị treo?", isPresented: present(app.$runToCancel), presenting: app.runToCancel) { run in
                Button("Hủy lượt chạy", role: .destructive) { Task { await app.model.cancelStuckRun(run) } }
                Button("Để nguyên", role: .cancel) {}
            } message: { _ in Text("Chỉ hủy được khi Worker đã báo heartbeat mới và không còn chạy lượt này. Kết quả trên Bitbucket trước khi hủy có thể chưa xác định; kiểm tra PR trước khi chạy lại.") }
            .confirmationDialog("Đăng xuất khỏi GitPulse?", isPresented: app.$confirmingLogout) {
                Button("Đăng xuất", role: .destructive) { Task { await app.model.logout() } }
                Button("Hủy", role: .cancel) {}
            } message: { Text("Mật khẩu đã nhớ trên Mac này sẽ bị xóa. Worker vẫn chạy nền.") }
    }

    private func present<Item>(_ item: Binding<Item?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }
}

/// The update window. It watches the update itself, so progress does not redraw the pages.
private struct UpdateSheetHost: ViewModifier {
    @ObservedObject var center: UpdateCenter
    let risks: () -> [String]

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $center.presenting) { UpdateCenterView(center: center, risks: risks).interactiveDismissDisabled(center.phase.isInstalling) }
            .onReceive(NotificationCenter.default.publisher(for: .checkForAppUpdate)) { _ in
                center.presenting = true
                center.perform(.check)
            }
    }
}

extension Notification.Name {
    /// Sent by the app menu.
    static let checkForAppUpdate = Notification.Name("GitPulse.checkForAppUpdate")
}

/// Launch, timers and wake-up. Nothing here waits for anything else.
private struct AppBackgroundWork: ViewModifier {
    let model: AppModel
    let gitModel: GitManagerModel
    let inbox: CommitInbox
    let page: AppPage
    // Kept outside body: a publisher made during a view update restarts its countdown,
    // so the slower ones would never fire while the VPN check updates the view every 2 s.
    private static let vpnTick = every(2), workTick = every(1), refreshTick = every(10), updateTick = every(600)

    func body(content: Content) -> some View {
        content
            .task {
                model.restoreLogin()
                model.reportFinishedUpdate()
                async let update: Void = model.updates.check()
                async let vpn: Void = model.checkVpnHealth()
                _ = await (update, vpn)
            }
            .onReceive(Self.vpnTick) { _ in
                Task { await model.checkVpnHealth() }
                inbox.tick(gitModel.repositories.map(\.path), app: model)
            }
            .onReceive(Self.workTick) { _ in
                model.pollPRs()
                model.tickQueue()
                model.pollTeamsPRs()
            }
            .onReceive(Self.refreshTick) { _ in Task { await model.refreshIfIdle() } }
            .onReceive(Self.updateTick) { _ in Task { await model.updates.check() } }
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
                Task { await model.resume() }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                refreshGit()
            }
            .onChange(of: page) { if page == .git { refreshGit() } }
    }

    private func refreshGit() {
        if gitModel.selectedPath != nil && !gitModel.busy { gitModel.refresh() }
    }

    private static func every(_ seconds: TimeInterval) -> Publishers.Autoconnect<Timer.TimerPublisher> {
        Timer.publish(every: seconds, on: .main, in: .common).autoconnect()
    }
}

@main struct BitbucketPRApproverApp: App {
    /// Before launch ends, so a click on a notification that started the app is not lost.
    init() {
        if let newer = AppPlace.successor(of: Bundle.main.bundleURL, version: AppModel.version, installed: AppModel.installLocation) {
            let open = Process()
            open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
                .contains { $0.bundleURL?.standardizedFileURL.path == newer.standardizedFileURL.path }
            // Both copies share one identifier, so without -n macOS would bring this one forward again.
            open.arguments = (running ? [] : ["-n"]) + [newer.path]
            if (try? open.run()) != nil {
                open.waitUntilExit()
                if open.terminationStatus == 0 { exit(EXIT_SUCCESS) }
            }
        }
        CommitNotifier.shared.activate()
    }

    var body: some Scene {
        WindowGroup { AppView() }
            .windowToolbarStyle(.unified)
            .defaultSize(width: 1280, height: 820)
            .commands {
                CommandGroup(after: .appInfo) {
                    Button("Kiểm tra cập nhật…") { NotificationCenter.default.post(name: .checkForAppUpdate, object: nil) }
                }
            }
    }
}
