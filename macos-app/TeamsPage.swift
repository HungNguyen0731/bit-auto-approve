import SwiftUI

enum TeamsSection: String, CaseIterable { case watch = "Theo dõi", jira = "Jira", history = "Lịch sử" }

extension AppView {
    var teamsPage: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= wideDetail
            VStack(spacing: 0) {
                teamsStatusBar
                Hairline()
                ScrollView {
                    integrationCards(wide: proxy.size.width >= 760)
                        .frame(maxWidth: 1160).padding([.horizontal, .top], Space.page)
                    Group {
                        switch teamsSection {
                        case .watch: teamsWatchSection
                        case .jira: jiraSection
                        case .history: teamsHistory(wide: wide)
                        }
                    }
                    .frame(maxWidth: 1160, alignment: .leading)
                    .padding(Space.page)
                    .frame(maxWidth: .infinity)
                }
                .fadeOnChange(of: teamsSection)
                teamsFooter
            }
        }
        .onAppear {
            // Loaded once, so leaving the page does not lose what is being typed.
            guard !teamsDraftLoaded else { return }
            draftTeamsConfig = model.teamsConfig
            teamsDraftLoaded = true
        }
    }

    private var teamsStatusBar: some View {
        FitLine(minLeading: 260) {
            Picker("Mục", selection: $teamsSection) {
                ForEach(TeamsSection.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            HStack(spacing: Space.m) {
                if model.teamsBusy {
                    ProgressView().controlSize(.small)
                    Text("Đang quét…").font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
                }
                Button("Quét ngay") { model.pollTeamsPRs(force: true) }
                    .disabled(model.teamsBusy || !model.teamsConfig.enabled)
            }
        }
        .frame(maxWidth: 1160)
        .padding(.horizontal, Space.page).padding(.vertical, 10)
        .frame(maxWidth: .infinity)
    }

    // MARK: Integrations

    /// Both cards read the saved settings and the last real result, never the form being edited.
    private func integrationCards(wide: Bool) -> some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: Space.l)) : AnyLayout(VStackLayout(spacing: Space.l))
        let teams = teamsConnection, jira = jiraConnection
        let site = JiraIssueReference.normalizedBase(model.teamsConfig.jiraBaseURL)
        let records = model.jiraSyncRecords.filter { $0.site == site }
        let sent = model.teamsNotices.filter { $0.state == "sent" }.count
        let unsure = model.teamsNotices.filter { ["sending", "uncertain"].contains($0.state) }.count
        return layout {
            IntegrationCard(symbol: "bubble.left.and.bubble.right.fill", name: "Microsoft Teams", purpose: "Báo PR đang mở vào nhánh đích",
                            state: teams.text, tone: teams.tone, status: model.teamsStatus,
                            figures: [("Đã gửi", sent), ("Chờ gửi", model.teamsNotices.filter { $0.state == "pending" }.count), ("Chưa rõ", unsure)],
                            selected: teamsSection == .watch) { teamsSection = .watch }
            IntegrationCard(symbol: "ticket.fill", name: "Jira", purpose: "Gắn PR và Fix Version vào task",
                            state: jira.text, tone: jira.tone, status: model.jiraSyncStatus,
                            figures: [("Đã đồng bộ", records.filter(\.complete).count), ("Chưa xong", records.filter { !$0.complete }.count)],
                            selected: teamsSection == .jira) { teamsSection = .jira }
        }
    }

    private var teamsConnection: (text: String, tone: Tone) {
        let config = model.teamsConfig
        if config.bearer.isEmpty { return ("Chưa thiết lập", .neutral) }
        return config.enabled ? ("Đang theo dõi", .success) : ("Đang tắt", .neutral)
    }

    private var jiraConnection: (text: String, tone: Tone) {
        let config = model.teamsConfig
        if config.jiraBaseURL.isEmpty { return ("Chưa thiết lập", .neutral) }
        if !config.syncJira { return ("Không đồng bộ", .neutral) }
        // Syncing happens inside the Teams scan, so it stands still while that is off.
        return config.enabled ? ("Đang đồng bộ", .success) : ("Chờ bật theo dõi", .warning)
    }

    private var teamsFooter: some View {
        HStack(spacing: Space.s) {
            StateLabel(teamsDraftChanged ? "Có thay đổi chưa lưu" : "Đã lưu", tone: teamsDraftChanged ? .warning : .neutral,
                       symbol: teamsDraftChanged ? "pencil.circle.fill" : "checkmark.circle")
            Spacer()
            if teamsDraftChanged {
                Button("Hoàn tác") { draftTeamsConfig = model.teamsConfig }.disabled(model.teamsBusy)
            }
            Button("Lưu") { model.saveTeamsConfig(draftTeamsConfig) }
                .buttonStyle(.primaryAction).keyboardShortcut("s").disabled(model.teamsBusy)
        }
        .frame(maxWidth: 1160)
        .padding(.horizontal, Space.page).padding(.vertical, Space.m)
        .frame(maxWidth: .infinity)
        .background(AppPalette.canvas).overlay(alignment: .top) { Hairline() }
    }

    private var teamsDraftChanged: Bool {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(draftTeamsConfig)) != (try? encoder.encode(model.teamsConfig))
    }

    // MARK: Watch

    private var teamsWatchSection: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            SectionGroup("Theo dõi", inset: true) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    SwitchRow(title: "Thông báo PR đang mở vào nhánh đích",
                              detail: "Báo cả PR tạo trước lúc bật, mỗi PR một lần. Quét tối thiểu mỗi 60 giây khi app mở, dùng tài khoản đã chọn ở trang Môi trường.",
                              isOn: $draftTeamsConfig.enabled)
                    Hairline().padding(.vertical, Space.s)
                    FieldRow(label: "Repository") {
                        TextInput(label: "Repository", prompt: "workspace/repo, ngăn bằng dấu phẩy", text: $draftTeamsConfig.repositories)
                        Button("Lấy repository từ Jobs") {
                            draftTeamsConfig.repositories = Set(model.jobs.flatMap { $0.rules.repositories }.compactMap(PRIdentity.repository))
                                .sorted().joined(separator: ", ")
                        }
                        .fixedSize()
                    }
                    FieldRow(label: "Nhánh đích") {
                        TextInput(label: "Nhánh đích", prompt: "prod (hoặc prod, production)", text: $draftTeamsConfig.branches)
                    }
                }
                .padding(Space.l)
            }
            SectionGroup("Kết nối Teams",
                         detail: "Lấy từ request POST /messages của Teams. Bearer là bắt buộc; khi hết hạn, dán token mới rồi lưu. Thông tin nằm trong kho mã hóa trên Mac, không gửi lên server GitPulse.",
                         inset: true) {
                DisclosureGroup("Thông tin request") {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        FieldRow(label: "Request URL") {
                            TextInput(label: "Request URL", prompt: "https://teams.cloud.microsoft/api/chatsvc/…/messages", text: $draftTeamsConfig.endpoint)
                        }
                        FieldRow(label: "fromUserId") {
                            TextInput(label: "fromUserId", prompt: "8:orgid:<UUID trong payload>", text: $draftTeamsConfig.sender)
                        }
                        FieldRow(label: "Bearer token") {
                            TextInput(label: "Bearer token", prompt: "Authorization: Bearer …", secure: true, text: $draftTeamsConfig.bearer)
                        }
                        FieldRow(label: "Cookie") {
                            TextInput(label: "Cookie", prompt: "Tùy chọn", secure: true, text: $draftTeamsConfig.cookie)
                        }
                        FieldRow(label: "CSRF") {
                            TextInput(label: "CSRF", prompt: "Tùy chọn", secure: true, text: $draftTeamsConfig.csrf)
                        }
                        FieldRow(label: "Tên header CSRF") {
                            TextInput(label: "Tên header CSRF", prompt: "x-csrftoken", text: $draftTeamsConfig.csrfHeader)
                        }
                    }
                    .padding(.top, Space.m)
                }
                .font(GPType.control)
                .padding(Space.l)
            }
        }
    }

    // MARK: Jira

    private var jiraSection: some View {
        let authType = draftTeamsConfig.jiraAuthType ?? "none"
        return VStack(alignment: .leading, spacing: Space.xl) {
            SectionGroup("Kết nối Jira", inset: true) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    FieldRow(label: "Jira URL") {
                        TextInput(label: "Jira URL hoặc link board", prompt: "https://company.atlassian.net hoặc link board",
                                  text: $draftTeamsConfig.jiraBaseURL)
                    }
                    FieldRow(label: "Xác thực") {
                        Picker("Xác thực", selection: optional(\.jiraAuthType, default: "none")) {
                            Text("Không đăng nhập (ticket public)").tag("none")
                            Text("Email và API token Atlassian").tag("basic")
                            Text("OAuth access token (Bearer)").tag("bearer")
                            Text("Session Cookie").tag("cookie")
                        }
                        .labelsHidden().fixedSize()
                    }
                    if authType == "basic" {
                        FieldRow(label: "Email Atlassian") {
                            TextInput(label: "Email Atlassian", text: optional(\.jiraUsername, default: ""))
                        }
                    }
                    if authType != "none" {
                        FieldRow(label: authType == "cookie" ? "Cookie" : "Token") {
                            TextInput(label: authType == "cookie" ? "Cookie" : "Token", secure: true, text: optional(\.jiraCredential, default: ""))
                        }
                    }
                    if ["basic", "bearer"].contains(authType) {
                        FieldRow(label: "Kết nối API") {
                            Picker("Kết nối API", selection: optional(\.jiraAPIRoute, default: "auto")) {
                                Text("Tự động").tag("auto")
                                Text("Token thường (Jira site)").tag("site")
                                Text("Token có scopes (Atlassian API)").tag("scoped")
                            }
                            .labelsHidden().fixedSize()
                        }
                    }
                    Hairline().padding(.vertical, Space.s)
                    SwitchRow(title: "Gắn PR vào task và release chưa phát hành mới nhất",
                              isOn: Binding(get: { draftTeamsConfig.jiraSyncEnabled != false }, set: { draftTeamsConfig.jiraSyncEnabled = $0 }))
                }
                .padding(Space.l)
            }
            SectionGroup("Thử kết nối", detail: "Nút Kiểm tra chỉ đọc dữ liệu bằng cấu hình đang nhập, không ghi vào Jira hay Teams.", inset: true) {
                VStack(alignment: .leading, spacing: Space.s) {
                    FieldRow(label: "Thử với ticket") {
                        TextInput(label: "Thử với ticket", prompt: "DP2-433", text: $jiraTestIssue).frame(width: 200)
                        Button("Kiểm tra") { Task { await model.testJira(config: draftTeamsConfig, issue: jiraTestIssue) } }
                            .disabled(model.jiraTesting || jiraTestIssue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if model.jiraTesting { ProgressView().controlSize(.small) }
                    }
                    if !model.jiraTestMessage.isEmpty {
                        Text(model.jiraTestMessage).font(GPType.body).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(Space.l)
            }
            DisclosureGroup("Cách đồng bộ Jira") {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("App thêm link PR vào task và thêm Fix Version là release chưa phát hành, chưa archive, mới nhất theo thứ tự Jira. Version có sẵn được giữ; task đã đồng bộ không tự chuyển sang release sau.")
                    Text("Mã Jira lấy từ tiêu đề, mô tả và comment chưa xóa. Comment mới được kiểm tra mỗi 5 phút hoặc khi quét ngay. Thêm ticket sau khi đã thông báo vẫn đồng bộ Jira nhưng không gửi lại Teams.")
                    Text("Cần quyền Browse Projects, Link Issues, Edit Issues và token có scope đọc/ghi Jira. Lỗi Jira không chặn thông báo Teams.")
                }
                .font(GPType.body).foregroundStyle(AppPalette.inkMuted)
                .frame(maxWidth: 720, alignment: .leading).padding(.top, Space.s)
            }
            .font(GPType.control)
        }
    }

    private func optional(_ path: WritableKeyPath<TeamsNotificationConfig, String?>, default value: String) -> Binding<String> {
        Binding(get: { draftTeamsConfig[keyPath: path] ?? value }, set: { draftTeamsConfig[keyPath: path] = $0 })
    }

    // MARK: History

    private func teamsHistory(wide: Bool) -> some View {
        let columns = wide ? AnyLayout(ShareColumns(shares: [50, 50], spacing: Space.xl, top: true))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xl))
        return columns {
            teamsNoticesSection
            jiraRecordsSection
        }
    }

    private var jiraRecordsSection: some View {
        let site = JiraIssueReference.normalizedBase(model.teamsConfig.jiraBaseURL)
        let records = Array(model.jiraSyncRecords.filter { $0.site == site }.prefix(100))
        return SectionGroup("Đồng bộ Jira", inset: true) {
            if records.isEmpty { EmptyState(symbol: "ticket", title: "Chưa có PR nào được đồng bộ",
                           message: "PR gắn mã task Jira sẽ hiện ở đây sau lần quét có đồng bộ.") }
            ForEach(records) { record in
                if record.id != records.first?.id { RowDivider(inset: 48) }
                historyRow("\(record.repository) #\(record.number) → \(record.ticket)", record.detail, done: record.complete) { EmptyView() }
            }
        }
        .textSelection(.enabled)
    }

    private var teamsNoticesSection: some View {
        let notices = Array(model.teamsNotices.prefix(50))
        return SectionGroup("Thông báo đã gửi",
                            detail: "Nếu mất mạng hoặc đóng app giữa lúc gửi, trạng thái là chưa xác định và app không tự gửi lại. Hãy kiểm tra chat Teams trước.",
                            inset: true) {
            if notices.isEmpty { EmptyState(symbol: "paperplane", title: "Chưa gửi thông báo nào",
                           message: "Mỗi PR đang mở vào nhánh đích được báo một lần, kết quả ghi lại ở đây.") }
            ForEach(notices) { notice in
                if notice.id != notices.first?.id { RowDivider(inset: 48) }
                historyRow("\(notice.repository) #\(notice.number): \(notice.title)",
                           "\(formatNoticeDate(notice.observedAt)) · \(notice.detail)", done: notice.state == "sent") {
                    if let url = URL(string: "https://bitbucket.org/\(notice.repository)/pull-requests/\(notice.number)") {
                        Link("Mở PR", destination: url).font(GPType.control)
                    }
                }
            }
        }
    }

    private func formatNoticeDate(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .numeric, time: .shortened, locale: Locale(identifier: "vi_VN")))
    }

    private func historyRow<Trailing: View>(_ title: String, _ detail: String, done: Bool,
                                            @ViewBuilder trailing: () -> Trailing) -> some View {
        let tone: Tone = done ? .success : .warning
        return HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Image(systemName: tone.symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(tone.color).frame(width: 20)
                .accessibilityLabel(done ? "Xong" : "Chưa xong")
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title).font(GPType.row).lineLimit(2).help(title)
                Text(detail).font(GPType.body).foregroundStyle(AppPalette.inkMuted).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Space.s)
            trailing()
        }
        .padding(.horizontal, Space.l).padding(.vertical, 10)
    }
}

/// One outside service: what it does here, where it stands and what came of it.
private struct IntegrationCard: View {
    let symbol: String
    let name: String
    let purpose: String
    let state: String
    let tone: Tone
    let status: String
    let figures: [(label: String, value: Int)]
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(alignment: .top, spacing: Space.m) {
                    IconTile(symbol: symbol, tone: tone == .neutral ? .neutral : .info, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(GPType.section)
                        Text(purpose).font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
                    }
                    Spacer(minLength: Space.s)
                    StateLabel(state, tone: tone, symbol: tone == .neutral ? "circle.dashed" : nil)
                }
                HStack(spacing: Space.xl) {
                    ForEach(figures, id: \.label) { figure in
                        VStack(alignment: .leading, spacing: 0) {
                            Text("\(figure.value)").font(GPType.title).monospacedDigit().contentTransition(.numericText())
                            Text(figure.label).font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
                        }
                    }
                }
                Hairline()
                Text(status).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).multilineTextAlignment(.leading)
                    .lineLimit(3, reservesSpace: false).frame(maxWidth: .infinity, alignment: .leading).help(status)
            }
            .foregroundStyle(AppPalette.ink)
            .padding(Space.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .liftingCard(hovering)
        }
        .buttonStyle(CardButtonStyle())
        .onHover { hovering = $0 }
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(AppPalette.blue, lineWidth: 1.5).opacity(selected ? 1 : 0).allowsHitTesting(false)
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint("Mở phần thiết lập")
    }
}
