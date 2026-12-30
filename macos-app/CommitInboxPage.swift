import AppKit
import SwiftUI

/// Committed branches, one line each: what it is, where it should go, and the button that sends it there.
struct CommitInboxView: View {
    @ObservedObject var inbox: CommitInbox
    @ObservedObject var model: AppModel
    @ObservedObject private var notifier = CommitNotifier.shared
    /// Whether the Git page has any repository to watch.
    let watching: Bool
    let openGit: (String?) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let visible = inbox.visible, waiting = visible.filter(\.needsPullRequest), sent = visible.filter { !$0.needsPullRequest }
        PageBody {
            if notifier.blocked {
                InlineNotice(tone: .warning, title: "macOS đang chặn thông báo của GitPulse",
                             message: "Nhánh mới vẫn hiện ở đây, nhưng bạn sẽ không thấy thông báo khi commit.") {
                    Button("Mở Cài đặt macOS") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
                    }
                }
            }
            if !inbox.readError.isEmpty, !visible.isEmpty {
                InlineNotice(tone: .warning, title: "Chưa đọc được PR đang mở", message: inbox.readError) {
                    Button("Thử lại") { Task { await inbox.refreshOpen(model, force: true) } }.disabled(inbox.reading)
                }
            }
            if visible.isEmpty {
                EmptyState(symbol: "arrow.triangle.branch", title: watching ? "Không có nhánh nào chờ tạo PR" : "Chưa có kho mã để theo dõi",
                           message: watching ? "Commit bằng GitPulse, Terminal hay VS Code đều được. Mỗi nhánh sẽ hiện một dòng ở đây, tạo PR xong thì tự ẩn."
                           : "Thêm thư mục chứa kho mã trong mục Git. Sau đó mỗi nhánh bạn commit sẽ hiện ở đây.", art: .repository) {
                    Button(watching ? "Mở Git" : "Thêm kho mã") { openGit(nil) }.buttonStyle(ActionButtonStyle(prominent: !watching))
                }
                .padding(.top, 40)
            }
            section("Chờ tạo PR", detail: "Chọn nhánh đích rồi bấm tạo. App tự push, thêm người review Bitbucket đề xuất, xong thì ẩn dòng.", waiting)
            section("Đã có PR, còn việc", detail: "Push commit mới vào PR đang mở, hoặc tạo nốt PR còn thiếu.", sent)
        }
        .animation(reduceMotion ? nil : Motion.enter, value: visible.map { $0.id + ($0.needsPullRequest ? "" : "+") })
        .task { await inbox.refreshOpen(model) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await inbox.refreshOpen(model) }
        }
    }

    @ViewBuilder private func section(_ title: String, detail: String, _ records: [BranchRecord]) -> some View {
        if !records.isEmpty {
            SectionGroup("\(title) (\(records.count))", detail: detail, inset: true) {
                ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                    if index > 0 { RowDivider(inset: 60) }
                    CommitRow(record: record, inbox: inbox, model: model, openGit: openGit).entrance("commits", index: index)
                }
            }
        }
    }
}

private struct CommitRow: View {
    let record: BranchRecord
    @ObservedObject var inbox: CommitInbox
    let model: AppModel
    let openGit: (String?) -> Void
    @State private var editing = false
    @State private var hovering = false

    private var status: String? { inbox.working[record.id] }
    private var failures: [String: String] { inbox.failures[record.id] ?? [:] }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.m) {
                IconTile(symbol: record.needsPullRequest ? "arrow.triangle.branch" : "arrow.triangle.pull",
                         tone: record.needsPullRequest ? .info : .success)
                FitLine(minLeading: 210) {
                    summary
                    HStack(spacing: Space.s) {
                        targets
                        action.frame(minWidth: 108, alignment: .trailing)
                        menu
                    }
                }
            }
            problems
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.m)
        .background(hovering ? AppPalette.subtleFill.opacity(0.6) : .clear)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .animation(Motion.fade, value: status)
        .contextMenu { menuItems }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Nhánh \(record.branch), \(record.repository)")
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: Space.s) {
                Text(record.branch).font(.system(size: 13, weight: .semibold, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                if record.commits > 1 {
                    Text("\(record.commits) commit").font(GPType.caption).monospacedDigit().foregroundStyle(AppPalette.inkMuted)
                        .contentTransition(.numericText()).padding(.horizontal, 7).frame(height: 18)
                        .background(AppPalette.subtleFill, in: Capsule()).fixedSize()
                }
            }
            Text(record.subject).font(GPType.body).lineLimit(1).truncationMode(.tail).fadeOnChange(of: record.commit)
            // Minutes pass without anything else changing.
            TimelineView(.everyMinute) { _ in
                Text("\(record.repository) · \(age)").font(GPType.meta).foregroundStyle(AppPalette.inkMuted).lineLimit(1).truncationMode(.middle)
            }
        }
        .help("\(record.branch)\n\(record.subject)\n\(record.repository) · \(record.commit.prefix(10)) · \(clockTime(record.date))")
    }

    private var age: String { relativeDate(record.date.formatted(.iso8601)) }

    private var targets: some View {
        HStack(spacing: 6) {
            ForEach(record.targets, id: \.self) { target in
                TargetChip(target: target, open: record.open[target], selected: record.pending.contains(target),
                           failed: failures[target] != nil) { inbox.toggle(target, for: record.id) }
            }
        }
        .disabled(status != nil)
    }

    @ViewBuilder private var action: some View {
        if let status {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(status).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).lineLimit(1).fixedSize()
            }
            .accessibilityElement(children: .combine)
        } else if !record.pending.isEmpty {
            Button(record.pending.count > 1 ? "Tạo \(record.pending.count) PR" : "Tạo PR") { Task { await inbox.create(record.id, app: model) } }
                .buttonStyle(.primaryAction).monospacedDigit()
                .accessibilityLabel("Tạo PR từ \(record.branch) vào \(record.pending.joined(separator: ", "))")
        } else if record.needsPullRequest {
            Button("Tạo PR") {}.buttonStyle(.primaryAction).disabled(true).help("Chọn ít nhất một nhánh đích")
        } else {
            Button("Push") { Task { await inbox.push(record.id) } }.help("Commit mới nhất chưa có trên Bitbucket")
        }
    }

    private var menu: some View {
        Menu { menuItems } label: { Image(systemName: "ellipsis").font(.system(size: 14, weight: .medium)).frame(width: 28, height: 28) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .foregroundStyle(AppPalette.inkMuted).accessibilityLabel("Thao tác khác cho \(record.branch)")
            .popover(isPresented: $editing, arrowEdge: .bottom) { CommitRowEditor(record: record, inbox: inbox) { editing = false } }
    }

    @ViewBuilder private var menuItems: some View {
        Button("Sửa tiêu đề, mô tả, thêm nhánh đích…") { editing = true }.disabled(status != nil)
        Button("Mở kho mã trong Git") { openGit(record.path) }
        if !record.open.isEmpty {
            Divider()
            ForEach(record.open.sorted { $0.value.number < $1.value.number }, id: \.key) { target, pr in
                Button("Mở PR #\(String(pr.number)) vào \(target)") { if let url = URL(string: pr.url) { NSWorkspace.shared.open(url) } }
            }
            Button("Sao chép link PR") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(record.open.values.sorted { $0.number < $1.number }.map(\.url).joined(separator: "\n"), forType: .string)
            }
        }
        Divider()
        Button("Bỏ khỏi danh sách") { inbox.remove(record.id) }.disabled(status != nil)
    }

    @ViewBuilder private var problems: some View {
        let lines = [inbox.problems[record.id]].compactMap { $0 } + failures.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
        ForEach(lines, id: \.self) { line in
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
                Text(line).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            .font(GPType.meta).foregroundStyle(AppPalette.red).padding(.leading, 44)
        }
    }
}

/// A destination: ticked, not ticked, or the pull request it already has.
private struct TargetChip: View {
    let target: String
    let open: OpenPullRequest?
    let selected: Bool
    let failed: Bool
    let toggle: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let identity = EnvironmentIdentity(target)
        let tint = open != nil ? AppPalette.mint : failed ? AppPalette.red : identity.color
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        Button {
            if let open { if let url = URL(string: open.url) { NSWorkspace.shared.open(url) } } else { toggle() }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: open != nil ? "arrow.up.right" : selected ? "checkmark" : "plus")
                    .font(.system(size: 10, weight: .bold)).frame(width: 11)
                    .foregroundStyle(open != nil || selected ? tint : AppPalette.inkMuted)
                    .contentTransition(.symbolEffect(.replace)).accessibilityHidden(true)
                Text(open.map { "\(target) #\(String($0.number))" } ?? target).font(.system(size: 12, weight: open != nil || selected ? .semibold : .medium)).monospacedDigit()
                    .foregroundStyle(open != nil || selected ? AppPalette.ink : AppPalette.inkMuted)
            }
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 9).frame(height: 28)
            .background(open != nil ? AppPalette.successWash : selected ? identity.color.opacity(0.13) : hovering ? AppPalette.subtleFill : AppPalette.surface, in: shape)
            .overlay(shape.strokeBorder(open != nil ? .clear : selected || failed ? tint.opacity(0.55) : AppPalette.controlEdge))
            .contentShape(shape).contentShape(.focusEffect, shape)
        }
        .buttonStyle(CardButtonStyle())
        .opacity(enabled ? 1 : 0.6)
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .animation(Motion.release, value: selected)
        .help(open.map { "Mở PR #\($0.number) trên Bitbucket" } ?? (selected ? "Bỏ chọn \(target)" : "Chọn \(target)"))
        .accessibilityLabel(open.map { "Mở PR \($0.number) vào \(target)" } ?? "Nhánh đích \(target)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// What does not fit on the line. Saved when closed with Xong.
private struct CommitRowEditor: View {
    let record: BranchRecord
    let inbox: CommitInbox
    let close: () -> Void
    @State private var title = ""
    @State private var details = ""
    @State private var extra = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Nội dung PR").font(GPType.section).accessibilityAddTraits(.isHeader)
            field("Tiêu đề") { TextInput(label: "Tiêu đề", prompt: record.subject, text: $title) }
            field("Mô tả") {
                TextField("Mô tả", text: $details, prompt: Text("Không bắt buộc"), axis: .vertical).labelsHidden().lineLimit(3...6)
                    .padding(.vertical, 6).fieldChrome()
            }
            field("Thêm nhánh đích") { TextInput(label: "Thêm nhánh đích", prompt: "main, release/1.2", text: $extra) }
            Text("Để trống tiêu đề thì dùng nội dung commit mới nhất.").font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
            HStack(spacing: Space.s) {
                Spacer()
                Button("Hủy", action: close).keyboardShortcut(.cancelAction)
                Button("Xong") {
                    inbox.edit(record.id) { edited in
                        edited.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        edited.details = details
                        edited.extra = PullRequestTargets.list(ticked: [], typed: extra, source: record.branch)
                            .filter { !PullRequestTargets.standard.contains($0) }
                    }
                    close()
                }
                .buttonStyle(.primaryAction).keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.l).frame(width: 380)
        .font(GPType.body).foregroundStyle(AppPalette.ink).buttonStyle(.quiet)
        .onAppear { title = record.title; details = record.details; extra = record.extra.joined(separator: ", ") }
    }

    private func field(_ name: String, @ViewBuilder _ input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(name).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).accessibilityHidden(true)
            input()
        }
    }
}
