import SwiftUI

/// The update window: what is new, how far it is, and only the buttons that work right now.
struct UpdateCenterView: View {
    @ObservedObject var center: UpdateCenter
    /// Work a restart would cut short, read when the person asks to restart.
    let risks: () -> [String]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirming: [String] = []

    var body: some View {
        Group {
            if let version = center.welcome { UpdateSuccessView(center: center, version: version) } else { progress }
        }
        .buttonStyle(.quiet)
        .frame(width: 580)
        .background(AppPalette.surface)
        .onDisappear { center.sheetClosed() }
        .confirmationDialog("Khởi động lại khi đang có việc chạy?", isPresented: Binding(get: { !confirming.isEmpty }, set: { if !$0 { confirming = [] } })) {
            Button("Vẫn khởi động lại", role: .destructive) { center.perform(.restart) }
            Button("Chờ xong đã", role: .cancel) {}
        } message: {
            Text(confirming.joined(separator: ". ") + ". Khởi động lại bây giờ có thể làm việc này dừng giữa chừng.")
        }
    }

    private var progress: some View {
        VStack(spacing: 0) {
            header
            VStack(alignment: .leading, spacing: Space.l) {
                state
                if center.phase != .idle, center.phase != .upToDate { UpdateStageIndicator(phase: center.phase) }
                if center.manifest != nil { UpdateReleaseNotesView(center: center, version: center.manifest?.version ?? "") }
            }
            .padding(Space.xl)
            Hairline()
            footer.padding(.horizontal, Space.xl).padding(.vertical, Space.l)
        }
        .animation(reduceMotion ? nil : Motion.expand, value: center.phase)
    }

    private var header: some View {
        VStack(spacing: Space.s) {
            UpdateIllustration(scene: center.phase.scene)
            Text(title).font(GPType.title).foregroundStyle(AppPalette.ink).multilineTextAlignment(.center)
                .contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: Space.s) {
                Text("v\(center.current)").foregroundStyle(AppPalette.inkMuted)
                if let next = center.manifest?.version {
                    Image(systemName: "arrow.right").font(GPType.caption).foregroundStyle(AppPalette.inkFaint).accessibilityLabel("lên")
                    Text("v\(next)").foregroundStyle(AppPalette.ink).fontWeight(.semibold)
                }
            }
            .font(GPType.row).monospacedDigit()
            if !facts.isEmpty { Text(facts).font(GPType.meta).foregroundStyle(AppPalette.inkMuted) }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Space.l).padding(.bottom, Space.l)
        .background(UpdateBackdrop())
    }

    private var title: String {
        switch center.phase {
        case .idle: "Cập nhật GitPulse"
        case .checking: "Đang kiểm tra bản mới"
        case .upToDate: "Bạn đang dùng bản mới nhất"
        case .available: "Có bản cập nhật mới"
        case .downloading: "Đang tải bản cập nhật"
        case .paused: "Đã tạm dừng tải"
        case .verifying: "Đang xác minh bản tải về"
        case .ready: "Sẵn sàng cài đặt"
        case .installing: "Đang cài đặt"
        case .restarting: "Đang khởi động lại"
        case .failed(let stage, _, let offline):
            switch stage {
            case .check: offline ? "Chưa kết nối được để kiểm tra" : "Chưa kiểm tra được bản mới"
            case .download: offline ? "Mất kết nối khi đang tải" : "Chưa tải được bản mới"
            case .verify: "Bản tải về không qua được xác minh"
            case .install, .relaunch: "Chưa cài được bản mới"
            }
        }
    }

    private var facts: String {
        if center.phase == .checking { return "" }
        if center.phase == .upToDate {
            return center.lastChecked.map { "Kiểm tra lúc " + $0.formatted(date: .omitted, time: .shortened) } ?? ""
        }
        var parts: [String] = []
        if let date = center.releasedAt { parts.append("Phát hành " + date.formatted(.dateTime.day().month().year().locale(Locale(identifier: "vi")))) }
        if let size = center.manifest?.sizeBytes { parts.append("Dung lượng " + TransferMeter.size(Int64(size))) }
        if parts.isEmpty, let checked = center.lastChecked { parts.append("Kiểm tra lúc " + checked.formatted(date: .omitted, time: .shortened)) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var state: some View {
        switch center.phase {
        case .downloading, .paused:
            UpdateProgressView(meter: center.meter, paused: center.phase == .paused)
        case .checking, .verifying, .installing, .restarting:
            VStack(alignment: .leading, spacing: Space.s) {
                LiquidProgressBar(fraction: nil, label: title)
                Text(working).font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
            }
        case .ready:
            InlineNotice(tone: .success, title: "Đã tải xong và xác minh chữ ký",
                         message: "App sẽ đóng, cài vào \(AppModel.installLocation.path) rồi mở lại. Nếu cài lỗi, bản hiện tại được mở lại. Hãy lưu biểu mẫu đang sửa trước.")
        case .failed(let stage, let reason, let offline):
            InlineNotice(tone: offline ? .warning : .danger, title: reason,
                         message: stage == .install ? "App vẫn là bản \(center.current) và dùng bình thường."
                            : offline ? "Kiểm tra mạng rồi thử lại. Phần đã tải được giữ lại nếu server cho tải tiếp."
                            : "Bản đang dùng không bị thay đổi.")
        case .available:
            Text("Tải trong lúc bạn làm việc tiếp. App chỉ khởi động lại khi bạn đồng ý.")
                .foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
        case .upToDate, .idle:
            Text("App tự kiểm tra bản mới trong lúc đang mở.").foregroundStyle(AppPalette.inkMuted)
                .frame(maxWidth: .infinity)
        }
    }

    private var working: String {
        switch center.phase {
        case .checking: "Đang hỏi server về bản mới nhất."
        case .verifying: "Đối chiếu SHA-256, phiên bản và chữ ký của ứng dụng."
        case .installing: "Kiểm tra lại chữ ký trước khi thay bản cũ."
        default: "App sẽ đóng và tự mở lại."
        }
    }

    private var footer: some View {
        HStack(spacing: Space.s) {
            if center.phase.isWorking, !center.phase.isInstalling {
                Text("Đóng cửa sổ này, việc cập nhật vẫn tiếp tục.").font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
            }
            Spacer(minLength: Space.s)
            if !center.actions.contains(.later) {
                Button("Đóng") { center.presenting = false }.keyboardShortcut(.cancelAction).disabled(center.phase.isInstalling)
            }
            // The main action sits last, where macOS puts it.
            ForEach(center.actions.reversed(), id: \.self) { action in button(action) }
        }
    }

    @ViewBuilder private func button(_ action: UpdateAction) -> some View {
        switch action {
        case .updateNow, .resume, .retry, .restart, .check:
            Button(action.title) {
                let risks = action == .restart ? risks() : []
                if risks.isEmpty { center.perform(action) } else { confirming = risks }
            }
            .buttonStyle(.primaryAction).keyboardShortcut(.defaultAction)
        case .later:
            Button(action.title) { center.perform(action) }.keyboardShortcut(.cancelAction)
        default:
            Button(action.title) { center.perform(action) }
        }
    }
}

extension UpdateAction {
    var title: String {
        switch self {
        case .check: "Kiểm tra cập nhật"
        case .updateNow: "Cập nhật ngay"
        case .downloadInBackground: "Tải trong nền"
        case .pause: "Tạm dừng"
        case .resume: "Tiếp tục"
        case .cancel: "Hủy tải xuống"
        case .retry: "Thử lại"
        case .restart: "Khởi động lại ngay"
        case .later: "Để sau"
        }
    }
}

extension UpdatePhase {
    var scene: UpdateIllustration.Scene {
        switch self {
        case .checking: .searching
        case .idle, .available, .paused: .resting
        case .downloading: .receiving
        case .verifying: .scanning
        case .installing: .settling
        case .restarting: .restarting
        case .upToDate, .ready: .done
        case .failed: .failed
        }
    }
}

/// A calm wash behind the illustration; plain when transparency is reduced.
private struct UpdateBackdrop: View {
    @Environment(\.accessibilityReduceTransparency) private var plain

    var body: some View {
        if plain { AppPalette.raised } else {
            LinearGradient(colors: [Brand.electric.opacity(0.16), Brand.purple.opacity(0.09), .clear], startPoint: .top, endPoint: .bottom)
        }
    }
}

struct UpdateProgressView: View {
    let meter: TransferMeter
    let paused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(meter.amountText).font(GPType.row).foregroundStyle(AppPalette.ink)
                Spacer()
                if let percent = meter.percentText {
                    Text(percent).font(GPType.metric).foregroundStyle(AppPalette.ink)
                        .contentTransition(.numericText()).animation(Motion.number, value: percent)
                }
            }
            LiquidProgressBar(fraction: meter.fraction, active: !paused, label: "Đã tải")
            HStack {
                Text(paused ? "Đang tạm dừng" : meter.speedText.map { "Tốc độ \($0)" } ?? "Đang kết nối…")
                Spacer()
                if !paused, let left = meter.timeLeftText { Text(left) }
            }
            .font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
        }
        .monospacedDigit()
    }
}

/// Five stops joined by lines that fill as each one is really finished.
struct UpdateStageIndicator: View {
    let phase: UpdatePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(UpdateStage.allCases, id: \.self) { stage in
                let status = phase.status(of: stage)
                VStack(spacing: Space.s) {
                    HStack(spacing: 0) {
                        connector(done: status != .pending, hidden: stage == .check)
                        node(stage, status)
                        connector(done: status == .done, hidden: stage == .relaunch)
                    }
                    Text(stage.title).font(GPType.caption)
                        .foregroundStyle(status == .pending ? AppPalette.inkMuted : AppPalette.ink)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 6)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(stage.title): \(status.spoken)")
            }
        }
        .animation(reduceMotion ? nil : Motion.expand, value: phase)
    }

    private func connector(done: Bool, hidden: Bool) -> some View {
        Capsule().fill(AppPalette.controlEdge.opacity(0.35))
            .overlay(alignment: .leading) { Capsule().fill(AppPalette.blue).scaleEffect(x: done ? 1 : 0, anchor: .leading) }
            .frame(height: 2).padding(.horizontal, 3).opacity(hidden ? 0 : 1)
    }

    private func node(_ stage: UpdateStage, _ status: StageStatus) -> some View {
        let symbol = status == .done ? "checkmark" : status == .failed ? "exclamationmark" : stage.symbol
        let fill: Color = switch status {
        case .pending: AppPalette.subtleFill
        case .active: AppPalette.accentFill
        case .done: AppPalette.accentFill
        case .failed: AppPalette.dangerFill
        }
        return Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
            .foregroundStyle(status == .pending ? AppPalette.inkMuted : AppPalette.onFill)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 28, height: 28)
            .background(fill, in: Circle())
            .overlay(Circle().strokeBorder(AppPalette.blue.opacity(status == .active ? 0.35 : 0), lineWidth: 3).padding(-4))
    }
}

private extension StageStatus {
    var spoken: String {
        switch self {
        case .pending: "chưa tới"
        case .active: "đang làm"
        case .done: "xong"
        case .failed: "lỗi"
        }
    }
}

struct UpdateReleaseNotesView: View {
    @ObservedObject var center: UpdateCenter
    let version: String
    var limit: CGFloat = 170
    @State private var closed: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Có gì mới").font(GPType.section).foregroundStyle(AppPalette.ink).accessibilityAddTraits(.isHeader)
            switch center.notes {
            case .none, .loading:
                SkeletonRow()
            case .failed(let reason):
                HStack(spacing: Space.s) {
                    Text("Chưa tải được ghi chú. \(reason)").foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Tải lại") { center.loadNotes(version, again: true) }.controlSize(.small)
                }
            case .loaded(let notes) where notes.isEmpty:
                Text("Bản này không có ghi chú phát hành.").foregroundStyle(AppPalette.inkMuted)
            case .loaded(let notes):
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.m) {
                        ForEach(notes.sections) { section($0) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(Space.m)
                }
                .frame(height: limit)
                .insetSurface(Radius.control)
            }
        }
    }

    @ViewBuilder private func section(_ section: ReleaseNotes.Section) -> some View {
        let open = !closed.contains(section.id)
        VStack(alignment: .leading, spacing: Space.s) {
            if !section.title.isEmpty {
                Button {
                    withAnimation(Motion.expand) { if open { closed.insert(section.id) } else { closed.remove(section.id) } }
                } label: {
                    HStack(spacing: Space.s) {
                        if let category = section.category {
                            Image(systemName: category.symbol).foregroundStyle(AppPalette.blue).frame(width: 16).accessibilityHidden(true)
                        }
                        Text(section.category?.rawValue ?? section.title).font(GPType.row).foregroundStyle(AppPalette.ink)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(GPType.caption).foregroundStyle(AppPalette.inkMuted)
                            .rotationEffect(.degrees(open ? 90 : 0)).accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(open ? "Đang mở" : "Đang đóng")
            }
            if open {
                ForEach(section.items.indices, id: \.self) { index in
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Circle().fill(AppPalette.inkFaint).frame(width: 4, height: 4).offset(y: -3).accessibilityHidden(true)
                        Text(inline(section.items[index])).foregroundStyle(AppPalette.inkMuted)
                            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    }
                }
            }
        }
    }

    private func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}

/// Shown once, after the installer confirmed the new version and the app came back.
struct UpdateSuccessView: View {
    @ObservedObject var center: UpdateCenter
    let version: String

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: Space.s) {
                UpdateIllustration(scene: .done)
                Text("GitPulse đã được cập nhật").font(GPType.title).foregroundStyle(AppPalette.ink).accessibilityAddTraits(.isHeader)
                Text("Phiên bản \(version)").font(GPType.row).foregroundStyle(AppPalette.inkMuted).monospacedDigit()
            }
            .frame(maxWidth: .infinity).padding(.vertical, Space.l)
            .background(UpdateBackdrop())
            UpdateReleaseNotesView(center: center, version: version, limit: 220).padding(Space.xl)
            Hairline()
            HStack {
                Spacer()
                Button("Bắt đầu sử dụng") { center.closeWelcome() }.buttonStyle(.primaryAction).keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, Space.xl).padding(.vertical, Space.l)
        }
    }
}

/// The version under the app name. It becomes the update entry when there is something to say.
struct UpdateStatusBadge: View {
    @ObservedObject var center: UpdateCenter
    @AppStorage("lastUpdateNotice") private var noticed = ""
    @State private var showingNotice = false

    var body: some View {
        Button { showingNotice = false; center.show() } label: {
            HStack(spacing: Space.xs + 2) {
                switch center.phase {
                case .downloading, .paused:
                    CircularUpdateProgress(fraction: center.meter.fraction, size: 13)
                    Text((center.phase == .paused ? "Tạm dừng" : "Đang cập nhật") + (center.meter.percentText.map { " · \($0)" } ?? ""))
                case .checking:
                    CircularUpdateProgress(fraction: nil, size: 13)
                    Text("Đang kiểm tra…")
                case .verifying, .installing, .restarting:
                    CircularUpdateProgress(fraction: nil, size: 13)
                    Text("Đang cập nhật…")
                case .ready:
                    dot(AppPalette.mint)
                    Text("Sẵn sàng khởi động lại")
                case .failed(let stage, _, _) where stage != .check:
                    dot(AppPalette.red)
                    Text("Cập nhật lỗi")
                default:
                    if let next = center.pendingVersion {
                        dot(AppPalette.blue)
                        Text("v\(center.current) → v\(next)")
                    } else { Text("v\(center.current)") }
                }
            }
            .font(GPType.caption).monospacedDigit().lineLimit(1)
            .foregroundStyle(highlighted ? AppPalette.ink : AppPalette.inkMuted)
            .padding(.horizontal, highlighted ? Space.s : 0).padding(.vertical, highlighted ? 3 : 0)
            .background { if highlighted { Capsule().fill(AppPalette.blue.opacity(0.13)) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(center.pendingVersion.map { "Có bản cập nhật mới \($0)" } ?? "Phiên bản và cập nhật")
        .accessibilityLabel(center.pendingVersion.map { "Có bản cập nhật mới \($0)" } ?? "Phiên bản \(center.current)")
        .animation(Motion.fade, value: center.phase)
        .popover(isPresented: $showingNotice, arrowEdge: .trailing) { notice }
        .onChange(of: center.pendingVersion, initial: true) { _, version in
            guard let version, version != noticed, center.phase == .available, !center.presenting else { return }
            noticed = version
            showingNotice = true
        }
    }

    private var highlighted: Bool {
        if case .failed(let stage, _, _) = center.phase, stage != .check { return true }
        return center.pendingVersion != nil
    }

    private func dot(_ color: Color) -> some View { Circle().fill(color).frame(width: 6, height: 6).accessibilityHidden(true) }

    private var notice: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.m) {
                AppLogo(size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Có bản cập nhật mới").font(GPType.section).foregroundStyle(AppPalette.ink)
                    Text("v\(center.current) → v\(center.pendingVersion ?? "")").font(GPType.meta).foregroundStyle(AppPalette.inkMuted).monospacedDigit()
                }
            }
            HStack(spacing: Space.s) {
                Button("Để sau") { showingNotice = false }
                Button("Xem thay đổi") { showingNotice = false; center.show() }.buttonStyle(.primaryAction)
            }
        }
        .padding(Space.l)
        .buttonStyle(.quiet)
    }
}
