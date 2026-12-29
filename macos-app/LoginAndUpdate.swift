import AppKit
import SwiftUI

struct LoginView: View {
    @ObservedObject var model: AppModel
    @Binding var showingServerAddress: Bool
    @FocusState private var passwordFocused: Bool

    var body: some View {
        GeometryReader { proxy in
            // Scrolls only when the window is too short for the open "Nâng cao" part.
            ScrollView {
                HStack(spacing: 0) {
                    brand.frame(width: 304).frame(maxHeight: .infinity).background(AppPalette.band)
                    form.frame(width: 448).frame(maxHeight: .infinity).background(AppPalette.surface)
                }
                .frame(minHeight: 400)
                .fixedSize(horizontal: false, vertical: true)
                .clipShape(RoundedRectangle(cornerRadius: Radius.login, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.login, style: .continuous).strokeBorder(AppPalette.hairline).allowsHitTesting(false))
                .pageRise()
                .padding(.vertical, 44)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(AppPalette.ground)
        .overlay(alignment: .top) { Color.clear.frame(height: 44).contentShape(Rectangle()).gesture(WindowDragGesture()) }
        .onAppear { passwordFocused = true }
    }

    private var brand: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.m) {
                AppLogo(size: 40)
                Text("GitPulse").font(GPType.title).foregroundStyle(AppPalette.bandInk)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Space.xl)
            BranchArt(size: CGSize(width: 240, height: 100), key: "login", detailed: true)
            Spacer(minLength: Space.xl)
            Text("Worker trên Mac này vẫn chạy khi bạn chưa đăng nhập.")
                .font(GPType.body).foregroundStyle(AppPalette.bandMuted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.xxl)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Đăng nhập GitPulse").font(.system(size: 22, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Text("Nhập mật khẩu của server duyệt PR.").font(GPType.body).foregroundStyle(AppPalette.inkMuted)
            }
            VStack(alignment: .leading, spacing: Space.l) {
                LabeledInput(label: "Mật khẩu", error: model.busy ? "" : model.message) {
                    PasswordInput(placeholder: "Mật khẩu server", text: $model.password)
                        .focused($passwordFocused)
                        .onSubmit(submit)
                }
                Toggle("Nhớ mật khẩu, lần sau vào thẳng app", isOn: $model.rememberPassword).font(GPType.body)
                DisclosureGroup("Nâng cao", isExpanded: $showingServerAddress) {
                    LabeledInput(label: "Địa chỉ server", help: "Dùng HTTPS, hoặc localhost khi chạy thử.") {
                        TextInput(label: "Địa chỉ server", prompt: "https://…", text: $model.server).onSubmit(submit)
                    }
                    .padding(.top, Space.s)
                }
                .font(GPType.body)
            }
            Button(action: submit) {
                HStack(spacing: Space.s) {
                    if model.busy { ProgressView().controlSize(.small) }
                    Text(model.busy ? "Đang đăng nhập…" : "Đăng nhập")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.primaryAction).controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(model.busy || model.password.isEmpty || model.server.isEmpty)
        }
        .padding(Space.xxl)
    }

    private func submit() {
        guard !model.busy, !model.password.isEmpty else { return }
        Task { await model.login() }
    }
}

/// The session ended and there is no saved password that still works.
struct ReauthNotice: View {
    @ObservedObject var model: AppModel
    @State private var password = ""
    @State private var submitting = false

    var body: some View {
        InlineNotice(tone: .danger, title: "Phiên đăng nhập đã hết",
                     message: "Nhập lại mật khẩu server để tiếp tục. Dữ liệu trên màn hình vẫn giữ nguyên.") {
            HStack(spacing: Space.s) {
                PasswordInput(placeholder: "Mật khẩu server", text: $password).frame(width: 220).onSubmit(submit)
                Button(action: submit) {
                    if submitting { ProgressView().controlSize(.small) } else { Text("Đăng nhập lại") }
                }
                .buttonStyle(.primaryAction)
                .disabled(password.isEmpty || submitting)
            }
        }
    }

    private func submit() {
        guard !password.isEmpty, !submitting else { return }
        submitting = true
        Task {
            if await model.reauthenticate(password) {
                password = ""
                await model.refresh()
            }
            submitting = false
        }
    }
}

struct UpdateSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            HStack(spacing: Space.l) {
                AppLogo(size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("GitPulse \(model.availableUpdate?.version ?? "")").font(GPType.title)
                    Text("Bạn đang dùng bản \(AppModel.version)").foregroundStyle(AppPalette.inkMuted)
                }
                Spacer(minLength: 0)
            }
            VStack(spacing: Space.s) {
                InfoRow(label: "Cài vào", value: AppModel.installLocation.path)
                if let size = model.availableUpdate?.sizeBytes {
                    InfoRow(label: "Dung lượng", value: ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                }
            }
            if model.updateBusy { steps } else if !model.updateMessage.isEmpty {
                InlineNotice(tone: .danger, title: "Chưa cập nhật được", message: model.updateMessage)
            } else {
                Text("App tự đóng, cài bản mới vào đúng chỗ trên rồi mở lại. Nếu cài lỗi, bản hiện tại được mở lại. Hãy lưu biểu mẫu đang sửa trước.")
                    .font(GPType.body).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Để sau") { dismiss() }.keyboardShortcut(.cancelAction).disabled(model.updateBusy)
                Button(model.updateMessage.isEmpty ? "Cập nhật và mở lại" : "Thử lại") { Task { await model.installUpdate() } }
                    .buttonStyle(.primaryAction)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.updateBusy || model.availableUpdate == nil)
            }
        }
        .padding(Space.xl)
        .frame(width: 460)
        .background(AppPalette.canvas)
        .interactiveDismissDisabled(model.updateBusy)
        .buttonStyle(.quiet)
        .animation(reduceMotion ? nil : Motion.fade, value: model.updateStep)
    }

    private var steps: some View {
        let current = model.updateStep?.rawValue ?? 0
        return HStack(spacing: Space.s) {
            ForEach(AppUpdateStep.allCases, id: \.rawValue) { step in
                HStack(spacing: 6) {
                    if step.rawValue == current { ProgressView().controlSize(.small) } else {
                        Image(systemName: step.rawValue < current ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(step.rawValue < current ? AppPalette.mint : AppPalette.inkMuted)
                            .transition(.opacity)
                    }
                    Text(step.title).font(GPType.body.weight(step.rawValue == current ? .semibold : .regular))
                        .foregroundStyle(step.rawValue > current ? AppPalette.inkMuted : AppPalette.ink)
                }
                if step != AppUpdateStep.allCases.last { Rectangle().fill(AppPalette.hairline).frame(height: 1) }
            }
        }
        .frame(height: 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Bước \(current + 1) trên \(AppUpdateStep.allCases.count): \(model.updateStep?.title ?? "")")
    }
}
