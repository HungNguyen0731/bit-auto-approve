import AppKit
import SwiftUI

private enum SettingsSection: String, CaseIterable {
    case accounts = "Tài khoản", worker = "Worker", vpn = "VPN", app = "Ứng dụng"

    var symbol: String {
        switch self {
        case .accounts: return "person.crop.circle"
        case .worker: return "desktopcomputer"
        case .vpn: return "network.badge.shield.half.filled"
        case .app: return "macwindow"
        }
    }
}

extension AppView {
    var settingsPage: some View {
        GeometryReader { area in
            let wide = area.size.width >= wideDetail
            ScrollViewReader { proxy in
                VStack(spacing: 0) {
                    if !wide {
                        HStack(spacing: Space.xs) { settingsIndex(proxy); Spacer(minLength: 0) }
                            .frame(maxWidth: 808).padding(.horizontal, Space.page - Space.s).padding(.vertical, Space.s)
                        Hairline()
                    }
                    HStack(alignment: .top, spacing: 0) {
                        if wide {
                            VStack(alignment: .leading, spacing: Space.xxs) { settingsIndex(proxy) }
                                .frame(width: 156, alignment: .leading)
                                .padding(.top, Space.page).padding(.leading, max(Space.page, (area.size.width - 988) / 2))
                        }
                        ScrollView {
                            VStack(alignment: .leading, spacing: Space.xl) {
                                accountsSection.id(SettingsSection.accounts)
                                workerSection.id(SettingsSection.worker)
                                vpnSection.id(SettingsSection.vpn)
                                appSection.id(SettingsSection.app)
                                logoutRow
                            }
                            .frame(maxWidth: 808, alignment: .leading)
                            .padding(.vertical, Space.page).padding(.horizontal, wide ? Space.xl : Space.page)
                            .frame(maxWidth: .infinity, alignment: wide ? .leading : .center)
                        }
                    }
                }
            }
        }
    }

    /// Jumps to a section; it does not follow the scroll position.
    private func settingsIndex(_ proxy: ScrollViewProxy) -> some View {
        ForEach(SettingsSection.allCases, id: \.self) { section in
            Button {
                withAnimation(reduceMotion ? nil : Motion.page) { proxy.scrollTo(section, anchor: .top) }
            } label: {
                HStack(spacing: Space.s) {
                    Image(systemName: section.symbol).font(.system(size: 13, weight: .medium)).frame(width: 18).accessibilityHidden(true)
                    Text(section.rawValue).font(GPType.control)
                }
                .foregroundStyle(AppPalette.inkMuted)
                .padding(.horizontal, Space.s).frame(height: 32)
            }
            .buttonStyle(RowButtonStyle(radius: Radius.control))
            .accessibilityHint("Cuộn tới mục này")
        }
    }

    private var logoutRow: some View {
        FitLine(minLeading: 240) {
            Text("Đăng xuất sẽ xóa mật khẩu đã nhớ trên Mac này.").font(GPType.body).foregroundStyle(AppPalette.inkMuted)
            Button("Đăng xuất…", role: .destructive) { confirmingLogout = true }
        }
        .padding(.horizontal, Space.l)
    }

    // MARK: Accounts

    private var accountsSection: some View {
        SectionGroup("Tài khoản Bitbucket",
                     detail: "Đăng nhập một lần, app tự lưu vào đúng tài khoản theo email. Khi phiên hết hạn, app tự kết nối lại ngầm.",
                     inset: true) {
            if !model.oauthMessage.isEmpty {
                Label(model.oauthMessage, systemImage: model.oauthConnecting ? "hourglass" : "info.circle")
                    .font(GPType.body).foregroundStyle(AppPalette.inkMuted).padding(Space.l)
                Hairline()
            }
            if model.accounts.isEmpty {
                EmptyState(symbol: "key.horizontal", title: "Chưa có tài khoản",
                           message: "Đăng nhập Bitbucket để dùng cho job và theo dõi PR.", art: .approval) {
                    Button("Đăng nhập Bitbucket") { model.signInBitbucket() }.buttonStyle(.primaryAction)
                }
            }
            ForEach(model.accounts) { account in
                if account.id != model.accounts.first?.id { RowDivider(inset: 60) }
                SettingRow(symbol: "person.fill", title: account.name, detail: accountDetail(account)) {
                    if account.credentialSource == "oauth" {
                        Button("Kết nối lại") { Task { await model.connectBitbucket(accountId: account.id) } }
                            .disabled(model.oauthConnecting || model.needsReauth)
                    } else if account.authType == "session" {
                        Button("Kết nối lại") { model.reconnectBitbucket(account.id, forPipeline: false) }.disabled(model.bitbucketConnecting)
                    }
                    RowMenu(label: "Thao tác khác với \(account.name)") {
                        if account.credentialSource != "oauth" {
                            if account.authType == "session" {
                                Button("Đăng nhập lại từ đầu…") { model.signInBitbucket(account.id, forPipeline: false) }
                            }
                            Button("Sửa hoặc đổi token…") {
                                draftAccount = AccountDraft(account); accountError = ""; ownerPassword = ""; showingAccount = true
                            }
                        }
                        Button("Xóa…", role: .destructive) { accountToDelete = account }
                    }
                }
            }
        } trailing: {
            Menu {
                Button("Đăng nhập Bitbucket…") { model.signInBitbucket(forPipeline: false) }
                Button("Nhập token thủ công…") { newAccount() }
            } label: { MenuLabel("Thêm") }
            .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize()
        }
    }

    private func accountDetail(_ account: Account) -> String {
        let kind = account.credentialSource == "oauth" ? "Bitbucket OAuth" : (account.username ?? (account.authType == "session" ? "Phiên đăng nhập" : "Bearer"))
        return "\(kind) · \(account.tokenPreview) · \(model.jobs.filter { $0.accountId == account.id }.count) job sử dụng"
    }

    // MARK: Worker

    private var workerSection: some View {
        SectionGroup("Worker trên Mac",
                     detail: "Chạy job qua VPN và IP của máy này, kể cả khi đóng cửa sổ app. Các job được chạy lần lượt.",
                     inset: true) {
            if let local = model.workers.first(where: { $0.id == model.localWorkerId }) {
                let upgraded = local.supportsAccountLeases == true
                SettingRow(symbol: "desktopcomputer", title: local.name,
                           detail: "\(model.jobs.filter { $0.executionMode == "worker" && $0.workerId == local.id }.count) job được giao") {
                    StateLabel(!upgraded ? "Cần nâng cấp" : local.state == "ONLINE" ? "Đang chạy" : "Không phản hồi",
                               tone: !upgraded ? .warning : local.state == "ONLINE" ? .success : .danger)
                        .padding(.trailing, Space.xs)
                    Button(upgraded ? "Kiểm tra" : "Nâng cấp") { Task { await model.connectWorker() } }.disabled(model.busy)
                    RowMenu(label: "Thao tác khác với Worker") {
                        Button("Khởi động lại Worker") { Task { await model.restartWorker() } }.disabled(model.busy)
                        Button("Sao chép Worker ID") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(local.id, forType: .string)
                        }
                    }
                }
            } else {
                EmptyState(symbol: "desktopcomputer", title: "Chưa ghép Worker trên Mac này",
                           message: "App tự chuẩn bị Worker và cho chạy nền.", art: .worker) {
                    Button("Ghép và chạy nền") { Task { await model.connectWorker() } }
                        .buttonStyle(.primaryAction).disabled(model.busy)
                }
            }
        } trailing: {
            Button("Mở Town Board") { open(.townBoard) }
        }
    }

    // MARK: VPN

    private var vpnSection: some View {
        SectionGroup("VPN", inset: true) {
            HStack(alignment: .top, spacing: Space.m) {
                IconTile(symbol: "network.badge.shield.half.filled", tone: vpnTone)
                FitLine(minLeading: 260) {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        HStack(spacing: 6) {
                            Text(vpnText).font(GPType.row).contentTransition(.opacity)
                            Image(systemName: vpnTone.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(vpnTone.color)
                                .accessibilityHidden(true)
                        }
                        HStack(spacing: Space.xs) {
                            Text(model.vpnGatewayIp)
                            VpnLatencyText(latency: model.vpnLatency)
                        }
                        .monospacedDigit().foregroundStyle(AppPalette.inkMuted)
                        Text(model.vpnStatusMessage).foregroundStyle(AppPalette.inkMuted).lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    }
                    .font(GPType.body)
                    vpnActions
                }
            }
            .padding(Space.l)
            Hairline()
            SwitchRow(title: "Tự kết nối lại khi mất VPN",
                      detail: model.vpnAutoReconnect ? "Khi rớt mạng, app thử lại ngầm sau 5 giây."
                          : "Khi mất VPN, Worker dừng chờ và không tự kết nối lại.",
                      isOn: Binding(get: { model.vpnAutoReconnect }, set: { _ in model.toggleVpnAutoReconnect() }))
                .padding(.horizontal, Space.l).padding(.vertical, Space.m)
        }
        .animation(Motion.fade, value: model.vpnStatus)
    }

    private var vpnActions: some View {
        HStack(spacing: Space.s) {
            switch model.vpnStatus {
            case .reconnecting:
                Button("Hủy") { model.cancelVpnReconnect() }
                Button("Thử lại") { Task { await model.manualReconnectVpn() } }
            case .disconnected:
                Button("Kết nối lại") { Task { await model.manualReconnectVpn() } }.buttonStyle(.primaryAction)
            case .connected, .checking:
                EmptyView()
            }
            RowMenu(label: "Thao tác khác với VPN") {
                Button("Kiểm tra ngay") { Task { await model.checkVpnHealth() } }.disabled(model.vpnProbing)
                Button("Mở FortiClient") { model.openFortiClientApp() }
                if model.vpnStatus == .connected {
                    Divider()
                    Button("Ngắt kết nối VPN", role: .destructive) { Task { await model.manualDisconnectVpn() } }
                }
            }
        }
    }

    // MARK: App

    private var appSection: some View {
        SectionGroup("Ứng dụng", inset: true) {
            HStack(spacing: Space.m) {
                Text("Giao diện").font(GPType.control)
                Spacer()
                Picker("Giao diện", selection: $appearance) {
                    ForEach(AppAppearance.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            .padding(.horizontal, Space.l).padding(.vertical, Space.m)
            Hairline()
            VStack(spacing: Space.xs) {
                InfoRow(label: "Phiên bản", value: AppModel.version)
                InfoRow(label: "Đang chạy từ", value: Bundle.main.bundlePath)
                InfoRow(label: "Server", value: model.server)
                if Bundle.main.bundleURL.standardizedFileURL.path != AppModel.installLocation.path {
                    InlineNotice(tone: .info, title: "Bản cập nhật sẽ nằm ở thư mục khác",
                                 message: "Bản mới được cài vào \(AppModel.installLocation.path), không cần quyền quản trị. Mở bản cũ này thì app tự chuyển sang bản mới.")
                        .padding(.top, Space.s)
                }
            }
            .padding(.horizontal, Space.l).padding(.vertical, Space.m)
            Hairline()
            UpdateSettingsRow(center: model.updates)
                .padding(.horizontal, Space.l).padding(.vertical, Space.m)
        }
    }

    // MARK: Town Board

    var townBoardPage: some View {
        GenerativeAgentsBoardView(workersJson: workersJson, runsJson: runsJson)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var workersJson: String {
        jsonText(model.workers.map { worker in
            ["id": worker.id, "name": worker.name, "state": worker.state,
             "lastHeartbeatAt": worker.lastHeartbeatAt ?? "", "activeExecutionId": worker.activeExecutionId ?? ""]
        })
    }

    private var runsJson: String {
        jsonText(model.runs.prefix(30).map { run in
            var item: [String: Any] = [
                "executionId": run.executionId, "jobId": run.jobId, "jobName": run.jobName, "workerId": run.workerId,
                "status": run.status, "createdAt": run.createdAt,
                "approved": run.result?.approved ?? 0, "failed": run.result?.failed ?? 0
            ]
            if let reason = run.result?.failureReason { item["failureReason"] = reason }
            return item
        })
    }

    private func jsonText(_ list: [[String: Any]]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: list, options: .sortedKeys) else { return "[]" }
        return String(data: data, encoding: .utf8) ?? "[]"
    }
}

/// Secondary actions of a row, out of the way until needed.
struct RowMenu<Items: View>: View {
    let label: String
    @ViewBuilder let items: Items

    var body: some View {
        Menu { items } label: { Image(systemName: "ellipsis").accessibilityLabel(label) }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .tint(AppPalette.inkMuted)
            .fixedSize()
            .frame(minWidth: 28, minHeight: 28)
            .help(label)
    }
}

/// Account or machine: who it is, what is known about it, what can be done.
private struct SettingRow<Trailing: View>: View {
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: Space.m) {
            IconTile(symbol: symbol)
            FitLine(minLeading: 220) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(title).font(GPType.row).fixedSize(horizontal: false, vertical: true)
                    Text(detail).font(GPType.body).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: Space.s) { trailing }
            }
        }
        .padding(.horizontal, Space.l).padding(.vertical, 10)
        .frame(minHeight: 56)
    }
}

private struct VpnLatencyText: View {
    @ObservedObject var latency: VpnLatency
    var body: some View {
        if let value = latency.milliseconds {
            Text("· \(value) ms").contentTransition(.numericText())
        }
    }
}

/// Where updating stands, with the same actions as the update window.
private struct UpdateSettingsRow: View {
    @ObservedObject var center: UpdateCenter

    var body: some View {
        FitLine(minLeading: 200) {
            HStack(spacing: Space.m) {
                if center.phase.isActive || center.phase == .paused {
                    CircularUpdateProgress(fraction: center.phase == .downloading || center.phase == .paused ? center.meter.fraction : nil, size: 20)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cập nhật").font(GPType.row).foregroundStyle(AppPalette.ink)
                    Text(detail).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: Space.s) {
                Button("Hiện trong Finder") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
                if center.phase.isWorking || center.manifest != nil {
                    Button("Xem bản cập nhật") { center.show() }.buttonStyle(.primaryAction)
                } else {
                    Button("Kiểm tra cập nhật") { center.perform(.check) }
                }
            }
        }
    }

    private var detail: String {
        switch center.phase {
        case .idle: "App tự kiểm tra bản mới trong lúc đang mở."
        case .checking: "Đang kiểm tra bản mới…"
        case .upToDate:
            "Bạn đang dùng bản mới nhất" + (center.lastChecked.map { ", kiểm tra lúc \($0.formatted(date: .omitted, time: .shortened))." } ?? ".")
        case .available: "Có bản \(center.pendingVersion ?? ""), chưa tải."
        case .downloading: "Đang tải \(center.meter.percentText ?? "") · \(center.meter.amountText)"
        case .paused: "Đã tạm dừng · \(center.meter.amountText)"
        case .verifying: "Đang xác minh bản tải về…"
        case .ready: "Bản \(center.pendingVersion ?? "") đã sẵn sàng, chờ khởi động lại."
        case .installing, .restarting: "Đang cài đặt…"
        case .failed(_, let reason, _): reason
        }
    }
}
