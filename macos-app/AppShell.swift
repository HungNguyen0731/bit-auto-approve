import AppKit
import Combine
import SwiftUI

enum AppPage: String, Hashable, CaseIterable {
    case overview, unfinishedPRs, jobs, runs, queue, environments, git, teams, settings, townBoard

    var title: String {
        switch self {
        case .overview: return "Tổng quan"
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
        ("", [.overview]),
        ("Pull request", [.unfinishedPRs, .jobs, .runs]),
        ("Triển khai", [.queue, .environments]),
        ("Công cụ", [.git, .teams])
    ]

    /// Group of the page, spoken with its title.
    var section: String {
        self == .townBoard ? AppPage.settings.title : Self.sections.first { $0.pages.contains(self) }?.title ?? ""
    }

    /// ⌘1–⌘8 in sidebar order; Settings keeps the system's ⌘,.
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
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State var page = AppPage.overview
    @State var draftAccount = AccountDraft()
    @State var draftJob = JobDraft()
    @State var showingAccount = false
    @State var showingJob = false
    @State var showingUpdate = false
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
    @State var loginRequest: BitbucketLoginRequest?
    @State var showingAccountLogin = false
    @State var accountSessionName = ""
    @State var missingCredentialAlert = false
    @State var showingServerAddress = false
    @State var showingCommands = false
    @AppStorage("sidebarHidden") var sidebarHidden = false
    @AppStorage(AppAppearance.key) var appearance = AppAppearance.system

    var body: some View {
        root
            .frame(minWidth: 1100, minHeight: 700)
            .background(AppPalette.ground)
            .overlay { commandPalette }
            // One owner for ⌘K, so it opens and closes with the sidebar shown or hidden.
            .background {
                if model.authenticated || model.restoring {
                    Button("Tìm nhanh", action: toggleCommands).keyboardShortcut("k").opacity(0).accessibilityHidden(true)
                }
            }
            .ignoresSafeArea(.container, edges: .top)
            .font(GPType.body)
            .foregroundStyle(AppPalette.ink, AppPalette.inkMuted, AppPalette.inkFaint)
            .animation(Motion.page, value: model.authenticated || model.restoring)
            .modifier(AppSheets(app: self))
            .modifier(AppBackgroundWork(model: model, gitModel: gitModel, page: page))
            .buttonStyle(.quiet)
            .onAppear { if appearance != .system { appearance.apply() } }
            .onChange(of: appearance) { appearance.apply() }
    }

    @ViewBuilder private var root: some View {
        if model.authenticated || model.restoring {
            HStack(spacing: 0) {
                if !sidebarHidden {
                    sidebar.frame(width: 212)
                        .background(AppPalette.ground)
                        .overlay(alignment: .trailing) { Rectangle().fill(AppPalette.hairline).frame(width: 1) }
                        .transition(reduceMotion ? .opacity : .move(edge: .leading))
                }
                detail.background(AppPalette.canvas)
            }
            .clipped()
            .transition(.opacity)
        } else {
            LoginView(model: model, showingServerAddress: $showingServerAddress).transition(.opacity)
        }
    }

    // MARK: Commands

    @ViewBuilder private var commandPalette: some View {
        if showingCommands, model.authenticated || model.restoring {
            CommandPalette(commands: commands) { withAnimation(Motion.paletteOut) { showingCommands = false } }
                .transition(.asymmetric(insertion: .identity, removal: .opacity))
        }
    }

    private func toggleCommands() {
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
        list.append(AppCommand(title: "Thêm account Bitbucket", group: "Thao tác", symbol: "person.badge.plus") { newAccount() })
        list.append(AppCommand(title: "Đăng nhập lại Bitbucket", group: "Thao tác", symbol: "key") {
            loginRequest = BitbucketLoginRequest(forPipeline: true)
        })
        list.append(AppCommand(title: "Kiểm tra cập nhật", group: "Thao tác", symbol: "arrow.down.circle") {
            Task { await model.checkForUpdate(manual: true) }
        })
        for option in AppAppearance.allCases where option != appearance {
            list.append(AppCommand(title: "Giao diện: \(option.title)", group: "Thao tác", symbol: "circle.lefthalf.filled") {
                appearance = option
            })
        }
        return list
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The window buttons sit in this strip.
            Color.clear.frame(height: 44).contentShape(Rectangle()).gesture(WindowDragGesture())
            HStack(spacing: 10) {
                AppLogo(size: 28)
                Text("GitPulse").font(.system(size: 16, weight: .semibold))
                Spacer(minLength: 0)
                Text(AppModel.version).font(GPType.meta).monospacedDigit().foregroundStyle(AppPalette.inkMuted)
                    .accessibilityLabel("Phiên bản \(AppModel.version)")
            }
            .padding(.leading, Space.xs).padding(.trailing, Space.s)
            .accessibilityElement(children: .combine)
            SearchField(action: toggleCommands).padding(.top, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(AppPage.sections, id: \.title) { section in
                        if !section.title.isEmpty {
                            Text(section.title).font(.system(size: 12, weight: .medium)).foregroundStyle(AppPalette.inkMuted)
                                .padding(.leading, Space.m).padding(.top, Space.l).padding(.bottom, Space.xs)
                                .accessibilityAddTraits(.isHeader)
                        }
                        ForEach(section.pages, id: \.self) { sidebarItem($0) }
                    }
                }
                .padding(.top, Space.m)
            }
            .scrollIndicators(.never)
            sidebarFooter
        }
        .padding(.horizontal, Space.m)
        .padding(.bottom, Space.m)
        // One marker for the whole list, so it glides from row to row.
        .backgroundPreferenceValue(SelectedRowKey.self) { anchor in
            GeometryReader { proxy in
                if let anchor {
                    let row = proxy[anchor]
                    SidebarMarker().frame(width: row.width, height: row.height).offset(x: row.minX, y: row.minY)
                        .animation(reduceMotion ? nil : Motion.marker, value: page)
                }
            }
        }
    }

    private func sidebarItem(_ item: AppPage) -> some View {
        SidebarButton(title: item.title, symbol: item.symbol, badge: badge(for: item), shortcut: item.shortcut,
                      selected: page == item || (item == .settings && page == .townBoard)) { open(item) }
    }

    private func badge(for item: AppPage) -> Int {
        switch item {
        case .unfinishedPRs: return model.unsuccessfulPRs.count
        case .queue: return model.queueItems.count
        default: return 0
        }
    }

    func open(_ item: AppPage) { page = item }

    /// Opens one exact run. A filter that would hide it is cleared.
    func openRun(_ id: String?) {
        runFilter = "Tất cả"
        runDeselected = false
        selectedRunId = id
        open(.runs)
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            if let update = model.availableUpdate {
                Button { showingUpdate = true } label: {
                    HStack(spacing: Space.s) {
                        if model.updateBusy { ProgressView().controlSize(.small) } else {
                            Image(systemName: "arrow.down.circle.fill").accessibilityHidden(true)
                        }
                        Text(model.updateBusy ? "Đang cập nhật…" : "Cập nhật \(update.version)")
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.primaryAction)
                .padding(.bottom, Space.s)
                .transition(.opacity)
            }
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Image(systemName: connectionTone.symbol).font(.system(size: 12)).foregroundStyle(connectionTone.color)
                    .frame(width: 20).accessibilityHidden(true)
                Text("Server: \(connectionText)").fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
            .padding(.horizontal, Space.m).padding(.vertical, 6)
            .help(connectionHelp)
            .accessibilityElement(children: .combine)
            sidebarItem(.settings)
        }
        .padding(.top, Space.s)
        .animation(Motion.fade, value: model.availableUpdate?.version)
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

    private var connectionHelp: String {
        model.connectionIssue.isEmpty ? model.server : model.server + "\n" + model.connectionIssue
    }

    // MARK: Detail

    private var detail: some View {
        VStack(spacing: 0) {
            topBar
            sessionNotice
            ZStack(alignment: .top) {
                if model.restoring { loadingPage } else { selectedPage.id(page).pageRise() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // Zero minimums: a wrapping notice reports a huge height at zero width, which made the split view outgrow the window.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .overlay(alignment: .bottom) { toast }
    }

    private var topBar: some View {
        PageToolbar(page: page, refreshedText: refreshedText, inset: sidebarHidden ? 78 : Space.m) {
            IconButton(label: sidebarHidden ? "Hiện thanh bên (⌃⌘S)" : "Ẩn thanh bên (⌃⌘S)", symbol: "sidebar.leading") {
                withAnimation(reduceMotion ? nil : Motion.sidebar) { sidebarHidden.toggle() }
            }
            .keyboardShortcut("s", modifiers: [.command, .control])
            if sidebarHidden {
                IconButton(label: "Tìm nhanh trang và thao tác (⌘K)", symbol: "magnifyingglass", action: toggleCommands)
            }
            if page == .townBoard {
                IconButton(label: "Quay lại Cài đặt", symbol: "chevron.left") { open(.settings) }
            }
        } trailing: {
            if page != .git {
                IconButton(label: "Làm mới (⌘R)", symbol: "arrow.clockwise", busy: pageLoading) { refreshPage() }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(pageLoading || model.restoring || model.needsReauth)
            }
            if createInToolbar {
                Button { newJob() } label: { Label("Tạo job", systemImage: "plus") }.buttonStyle(.primaryAction)
            }
        }
    }

    /// An empty page offers the same action in its body instead.
    private var createInToolbar: Bool {
        guard !model.restoring else { return false }
        return page == .overview && !model.runs.isEmpty || page == .jobs && !model.jobs.isEmpty
    }

    var refreshedText: String {
        guard page != .git, page != .settings, let date = model.lastRefreshAt else { return "" }
        return "Cập nhật lúc " + clockTime(date)
    }

    private var pageLoading: Bool {
        switch page {
        case .unfinishedPRs: return model.prsLoading
        case .runs: return model.historyLoading
        case .teams: return model.teamsBusy
        default: return model.busy
        }
    }

    private func refreshPage() {
        Task {
            switch page {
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
        case .unfinishedPRs: UnsuccessfulPRsView(model: model) { open(.git) }
        case .jobs: jobsPage
        case .runs: runsPage
        case .queue: DeploymentQueueView(model: model) { loginRequest = BitbucketLoginRequest(forPipeline: true) }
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

    var sessionDestinations: [(SessionDestination, String)] {
        model.accounts.filter { $0.authType == "session" }.map { (.account($0.id), "Account \($0.name) (cả job approve)") }
            + [(.newAccount, "Tạo account mới"), (.local, "Chỉ dùng trên máy này")]
    }

    var defaultSessionDestination: SessionDestination {
        let sessions = model.accounts.filter { $0.authType == "session" }
        if let selected = sessions.first(where: { $0.id == model.pipelineConfig.selectedAccountId }) { return .account(selected.id) }
        if sessions.count == 1 { return .account(sessions[0].id) }
        return sessions.isEmpty ? .newAccount : .local
    }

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

/// One page title on a bar that moves the window.
private struct PageToolbar<Leading: View, Trailing: View>: View {
    let page: AppPage
    let refreshedText: String
    let inset: CGFloat
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: Space.xs) {
            leading
            Text(page.title).font(GPType.title).lineLimit(1)
                .padding(.leading, Space.xs)
                .help(page.summary)
                .accessibilityLabel(page.section.isEmpty ? page.title : "\(page.section), \(page.title)")
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.m)
            Text(refreshedText).font(GPType.meta).monospacedDigit().foregroundStyle(AppPalette.inkMuted).fixedSize()
            trailing
        }
        .padding(.leading, inset)
        .padding(.trailing, Space.page)
        .frame(height: 52)
        .background { Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture()) }
        .overlay(alignment: .bottom) { Hairline() }
    }
}

/// Frame of the selected row, read by the sidebar to place its marker.
private struct SelectedRowKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

private struct SidebarMarker: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Radius.selection, style: .continuous).fill(AppPalette.navSelected)
            .overlay(alignment: .leading) {
                Capsule().fill(AppPalette.blue).frame(width: 3, height: 18).padding(.leading, 3)
            }
            .accessibilityHidden(true)
    }
}

private struct SidebarButton: View {
    let title: String
    let symbol: String
    let badge: Int
    let shortcut: Character?
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                Image(systemName: symbol).font(.system(size: 15, weight: selected ? .semibold : .regular)).frame(width: 20)
                    .foregroundStyle(selected ? AppPalette.blue : AppPalette.inkMuted).accessibilityHidden(true)
                Text(title).font(.system(size: 13, weight: selected ? .semibold : .medium)).lineLimit(1)
                Spacer(minLength: 0)
                if badge > 0 {
                    Text("\(badge)").font(.system(size: 12, weight: .medium)).monospacedDigit()
                        .foregroundStyle(AppPalette.inkMuted).contentTransition(.numericText())
                } else if hovering, let shortcut {
                    KeyHint(keys: "⌘\(shortcut)")
                }
            }
            .foregroundStyle(selected ? AppPalette.blue : AppPalette.ink)
            .padding(.horizontal, Space.m)
            .frame(height: 34)
            .contentShape(Rectangle())
            .background {
                RoundedRectangle(cornerRadius: Radius.selection, style: .continuous)
                    .fill(hovering && !selected ? AppPalette.navHover : .clear)
            }
        }
        .buttonStyle(.plain)
        .modifier(PageShortcut(key: shortcut))
        .anchorPreference(key: SelectedRowKey.self, value: .bounds) { selected ? $0 : nil }
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .accessibilityLabel(badge > 0 ? "\(title), \(badge) mục" : title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct PageShortcut: ViewModifier {
    let key: Character?

    @ViewBuilder func body(content: Content) -> some View {
        if let key { content.keyboardShortcut(KeyEquivalent(key), modifiers: .command) } else { content }
    }
}

/// Looks like a search field and opens the command palette.
private struct SearchField: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .medium)).frame(width: 20).accessibilityHidden(true)
                Text("Tìm nhanh")
                Spacer(minLength: 0)
                KeyHint(keys: "⌘K")
            }
            .foregroundStyle(AppPalette.inkMuted)
            .padding(.leading, Space.m).padding(.trailing, 7)
            .frame(height: 32)
            .background(AppPalette.surface, in: RoundedRectangle(cornerRadius: Radius.selection, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.selection, style: .continuous)
                .strokeBorder(hovering ? AppPalette.stroke : AppPalette.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .accessibilityLabel("Tìm nhanh trang và thao tác")
    }
}

/// Sheets and confirmations that any page can raise.
private struct AppSheets: ViewModifier {
    let app: AppView

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: app.$showingAccount) { app.accountForm }
            .sheet(isPresented: app.$showingJob) { app.jobForm }
            .sheet(isPresented: app.$showingUpdate) { UpdateSheet(model: app.model) }
            .sheet(isPresented: app.$showingPipelineConfig) { app.pipelineConfigSheet }
            // On the root view: Accounts, Overview and the server page all open it.
            .sheet(item: app.$loginRequest) { request in
                BitbucketLoginSheet(network: app.model.bitbucketLoginSession, destinations: app.sessionDestinations,
                                    initial: request.destination ?? app.defaultSessionDestination,
                                    pasteFirst: request.pasteFirst) { session, identity, destination in
                    await app.model.saveBitbucketSession(session, identity: identity, to: destination, forPipeline: request.forPipeline)
                }
            }
            .confirmationDialog("Xóa Bitbucket account?", isPresented: present(app.$accountToDelete),
                                presenting: app.accountToDelete) { account in
                Button("Xóa account", role: .destructive) { Task { await app.model.deleteAccount(account.id) } }
            } message: { _ in Text("Không thể khôi phục token đã xóa. Account đang được job sử dụng sẽ không bị xóa.") }
            .confirmationDialog("Xóa job?", isPresented: present(app.$jobToDelete), presenting: app.jobToDelete) { job in
                Button("Xóa job", role: .destructive) { Task { await app.model.deleteJob(job) } }
            } message: { _ in Text("Nếu job còn lượt đang chạy, hãy Restart Worker rồi hủy lượt treo trong Lịch sử chạy trước. Xóa job không thể hoàn tác.") }
            .confirmationDialog("Hủy lượt chạy bị treo?", isPresented: present(app.$runToCancel), presenting: app.runToCancel) { run in
                Button("Hủy lượt chạy", role: .destructive) { Task { await app.model.cancelStuckRun(run) } }
            } message: { _ in Text("Chỉ hủy được khi Worker đã báo heartbeat mới và không còn chạy lượt này. Kết quả trên Bitbucket trước khi hủy có thể chưa xác định; kiểm tra PR trước khi chạy lại.") }
            .confirmationDialog("Đăng xuất khỏi GitPulse?", isPresented: app.$confirmingLogout) {
                Button("Đăng xuất", role: .destructive) { Task { await app.model.logout() } }
            } message: { Text("Mật khẩu đã nhớ trên Mac này sẽ bị xóa. Worker vẫn chạy nền.") }
    }

    private func present<Item>(_ item: Binding<Item?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }
}

/// Launch, timers and wake-up. Nothing here waits for anything else.
private struct AppBackgroundWork: ViewModifier {
    let model: AppModel
    let gitModel: GitManagerModel
    let page: AppPage
    // Kept outside body: a publisher made during a view update restarts its countdown,
    // so the slower ones would never fire while the VPN check updates the view every 2 s.
    private static let vpnTick = every(2), workTick = every(1), refreshTick = every(10), updateTick = every(600)

    func body(content: Content) -> some View {
        content
            .task {
                model.restoreLogin()
                model.reportFinishedUpdate()
                async let update: Void = model.checkForUpdate()
                async let vpn: Void = model.checkVpnHealth()
                _ = await (update, vpn)
            }
            .onReceive(Self.vpnTick) { _ in Task { await model.checkVpnHealth() } }
            .onReceive(Self.workTick) { _ in
                model.pollPRs()
                model.tickQueue()
                model.pollTeamsPRs()
            }
            .onReceive(Self.refreshTick) { _ in Task { await model.refreshIfIdle() } }
            .onReceive(Self.updateTick) { _ in Task { await model.checkForUpdate() } }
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
    var body: some Scene {
        WindowGroup { AppView() }
            .windowStyle(.hiddenTitleBar)
            .defaultSize(width: 1280, height: 820)
    }
}
