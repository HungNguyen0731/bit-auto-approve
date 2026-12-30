import SwiftUI

/// Everything on the leading side: brand and version, search, pages, and how the app is connected.
struct AppSidebar: View {
    let app: AppView
    @ObservedObject var updates: UpdateCenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @State private var showingStatus = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.m) {
                AppLogo(size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text("GitPulse").font(.system(size: 15, weight: .semibold)).foregroundStyle(AppPalette.ink)
                    UpdateStatusBadge(center: updates)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.s).padding(.top, Space.xs)
            SearchField(action: app.toggleCommands).padding(.top, Space.l)
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(AppPage.sections, id: \.title) { section in
                        Text(section.title).font(GPType.caption).foregroundStyle(AppPalette.inkMuted)
                            .padding(.leading, Space.s).padding(.top, Space.l).padding(.bottom, Space.xs)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(section.pages, id: \.self) { row($0) }
                    }
                }
                .padding(.bottom, Space.s)
            }
            .scrollIndicators(.never)
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .onKeyPress(.upArrow) { step(-1) }
            .onKeyPress(.downArrow) { step(1) }
            footer
        }
        .padding(.horizontal, Space.m).padding(.bottom, Space.m)
        // One marker for the whole list, so it glides from row to row.
        .backgroundPreferenceValue(SelectedRowKey.self) { anchor in
            GeometryReader { proxy in
                if let anchor {
                    let frame = proxy[anchor]
                    SidebarMarker(focused: focused).frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
                        .animation(reduceMotion ? nil : Motion.marker, value: app.page)
                }
            }
        }
    }

    private func step(_ by: Int) -> KeyPress.Result {
        let pages = AppPage.sections.flatMap(\.pages) + [.settings]
        let current = pages.firstIndex(of: app.page == .townBoard ? .settings : app.page) ?? 0
        guard pages.indices.contains(current + by) else { return .handled }
        app.open(pages[current + by])
        return .handled
    }

    private func row(_ item: AppPage) -> some View {
        SidebarButton(title: item.title, symbol: item.symbol, badge: badge(for: item), shortcut: item.shortcut,
                      selected: app.page == item || (item == .settings && app.page == .townBoard)) { app.open(item) }
            .help(item.summary)
            .contextMenu {
                Button("Mở \(item.title)") { app.open(item) }
                switch item {
                case .commits, .unfinishedPRs, .runs, .overview:
                    Button("Mở và làm mới") { app.open(item); app.refreshPage(item) }.disabled(app.model.restoring || app.model.needsReauth)
                case .jobs:
                    Button("Tạo job…") { app.open(.jobs); app.newJob() }.disabled(app.model.restoring)
                case .settings:
                    Button("Thêm account Bitbucket…") { app.model.signInBitbucket(forPipeline: false) }.disabled(app.model.restoring)
                    Button("Kiểm tra cập nhật…") { updates.presenting = true; updates.perform(.check) }
                    Button("Mở Town Board") { app.open(.townBoard) }
                default: EmptyView()
                }
            }
    }

    private func badge(for item: AppPage) -> Int {
        switch item {
        case .commits: app.inbox.visible.count
        case .unfinishedPRs: app.model.unsuccessfulPRs.count
        case .queue: app.model.queueItems.count
        default: 0
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Button { showingStatus.toggle() } label: {
                HStack(spacing: Space.s) {
                    Image(systemName: worst.symbol).font(.system(size: 13)).foregroundStyle(worst.color).frame(width: 20)
                        .contentTransition(.symbolEffect(.replace)).accessibilityHidden(true)
                    Text(statusText).foregroundStyle(AppPalette.inkMuted).lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(AppPalette.inkFaint).accessibilityHidden(true)
                }
                .font(GPType.meta).padding(.horizontal, Space.s).frame(height: 30)
            }
            .buttonStyle(RowButtonStyle())
            .accessibilityLabel("Trạng thái kết nối: \(statusText)")
            .popover(isPresented: $showingStatus, arrowEdge: .trailing) { ConnectionStatusPanel(app: app) { showingStatus = false } }
            row(.settings)
        }
        .padding(.top, Space.s)
        .overlay(alignment: .top) { Hairline() }
        .animation(Motion.fade, value: statusText)
    }

    private var worst: Tone {
        let tones = app.connections.map(\.tone)
        return tones.contains(.danger) ? .danger : tones.contains(.warning) ? .warning : .success
    }

    /// Names the one thing that is wrong, or says that all is well.
    private var statusText: String {
        let wrong = app.connections.filter { $0.tone == .danger } + app.connections.filter { $0.tone == .warning }
        guard let first = wrong.first else { return "Đã kết nối" }
        return wrong.count == 1 ? "\(first.name): \(first.text)" : "\(first.name) và \(wrong.count - 1) mục khác"
    }
}

struct ConnectionItem: Identifiable {
    let name: String, symbol: String, text: String, detail: String, tone: Tone
    var id: String { name }
}

extension AppView {
    /// The links the app depends on, as they are right now.
    var connections: [ConnectionItem] {
        [ConnectionItem(name: "Server", symbol: "cloud", text: connectionText, detail: model.connectionIssue, tone: connectionTone),
         ConnectionItem(name: "Worker", symbol: "desktopcomputer", text: workerState.text, detail: localWorker?.name ?? "", tone: workerState.tone),
         ConnectionItem(name: "VPN", symbol: "lock.shield", text: vpnText, detail: "", tone: vpnTone)]
    }
}

private struct ConnectionStatusPanel: View {
    let app: AppView
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Kết nối").font(GPType.section).foregroundStyle(AppPalette.ink).accessibilityAddTraits(.isHeader)
            ForEach(app.connections) { item in
                HStack(alignment: .top, spacing: Space.m) {
                    Image(systemName: item.symbol).font(.system(size: 14)).foregroundStyle(AppPalette.inkMuted).frame(width: 20).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(GPType.row).foregroundStyle(AppPalette.ink)
                        if !item.detail.isEmpty {
                            Text(item.detail).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: Space.s)
                    StateLabel(item.text, tone: item.tone)
                }
                .accessibilityElement(children: .combine)
            }
            Hairline()
            InfoRow(label: "Tài khoản Bitbucket", value: app.model.accounts.isEmpty ? "Chưa có" : app.model.accounts.map(\.name).joined(separator: ", "))
            HStack {
                Spacer()
                Button("Mở Cài đặt") { close(); app.open(.settings) }
            }
        }
        .padding(Space.l).frame(width: 320)
        .font(GPType.body).buttonStyle(.quiet)
    }
}

/// Frame of the selected row, read by the sidebar to place its marker.
private struct SelectedRowKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

private struct SidebarMarker: View {
    let focused: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: Radius.selection, style: .continuous).fill(AppPalette.navSelected)
            .overlay { if focused { RoundedRectangle(cornerRadius: Radius.selection, style: .continuous).strokeBorder(AppPalette.blue, lineWidth: 2) } }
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
                    .symbolVariant(selected ? .fill : .none)
                    .foregroundStyle(selected ? AppPalette.blue : AppPalette.inkMuted).accessibilityHidden(true)
                Text(title).font(.system(size: 13, weight: selected ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 0)
                if hovering, let shortcut { KeyHint(keys: "⌘\(shortcut)") } else if badge > 0 {
                    Text("\(badge)").font(GPType.caption).monospacedDigit()
                        .foregroundStyle(selected ? AppPalette.blue : AppPalette.inkMuted).contentTransition(.numericText())
                        .padding(.horizontal, 7).frame(minWidth: 20).frame(height: 18)
                        .background(AppPalette.subtleFill, in: Capsule())
                }
            }
            .foregroundStyle(selected ? AppPalette.blue : AppPalette.ink)
            .padding(.horizontal, Space.s)
            .frame(height: 30)
            .contentShape(Rectangle())
            .background {
                RoundedRectangle(cornerRadius: Radius.selection, style: .continuous).fill(hovering && !selected ? AppPalette.navHover : .clear)
            }
        }
        .buttonStyle(.plain)
        .anchorPreference(key: SelectedRowKey.self, value: .bounds) { selected ? $0 : nil }
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .animation(Motion.number, value: badge)
        .accessibilityLabel(badge > 0 ? "\(title), \(badge) mục" : title)
        .accessibilityAddTraits(selected ? .isSelected : [])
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
            .padding(.leading, Space.s).padding(.trailing, 6)
            .frame(height: 30)
            .background(hovering ? AppPalette.navHover : AppPalette.subtleFill, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .accessibilityLabel("Tìm nhanh trang và thao tác")
    }
}
