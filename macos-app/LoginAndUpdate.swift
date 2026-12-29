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
