import AppKit
import SwiftUI

// MARK: - Inputs

/// Visible label, field, then help or error directly under it.
struct LabeledInput<Field: View>: View {
    let label: String
    var help: String = ""
    var error: String = ""
    @ViewBuilder let field: Field

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(label).font(GPType.control)
            field
            if !error.isEmpty {
                Label(error, systemImage: "exclamationmark.circle.fill").font(GPType.meta)
                    .foregroundStyle(AppPalette.red).fixedSize(horizontal: false, vertical: true)
            } else if !help.isEmpty {
                Text(help).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Label in a fixed column, control beside it, explanation below the control.
struct FieldRow<Field: View>: View {
    let label: String
    var help: String = ""
    @ViewBuilder let field: Field

    var body: some View {
        HStack(alignment: .top, spacing: Space.l) {
            Text(label).font(GPType.control).frame(width: 160, alignment: .leading).frame(minHeight: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: Space.s) { field }.frame(minHeight: 32)
                if !help.isEmpty {
                    Text(help).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Space.xs)
    }
}

/// Field that shows its own focus. The label is spoken; the visible one is beside it.
struct TextInput: View {
    let label: String
    var prompt: String = ""
    var secure = false
    @Binding var text: String
    @FocusState private var focus: Bool

    var body: some View {
        Group {
            if secure { SecureField(label, text: $text, prompt: Text(prompt)) } else { TextField(label, text: $text, prompt: Text(prompt)) }
        }
        .focused($focus)
        .fieldChrome(focused: focus)
    }
}

/// What a switch does on the left, the switch at the right edge.
struct SwitchRow: View {
    let title: String
    var detail: String = ""
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title).font(GPType.control)
                if !detail.isEmpty {
                    Text(detail).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
            Toggle(isOn: $isOn) { Text(title) }
                .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(AppPalette.switchOn)
                .accessibilityHint(detail)
        }
        .frame(minHeight: 40)
    }
}

/// Title of a pull-down drawn like the other buttons.
struct MenuLabel: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(AppPalette.inkMuted)
                .accessibilityHidden(true)
        }
    }
}

/// A pop-up choice drawn like the other controls: the button shows the current value.
struct ChoiceMenu<Value: Hashable, Items: View>: View {
    let label: String
    let value: String
    @Binding var selection: Value
    @ViewBuilder let items: Items

    var body: some View {
        Menu {
            Picker(label, selection: $selection) { items }.pickerStyle(.inline).labelsHidden()
        } label: { MenuLabel(value) }
            .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden)
            .lineLimit(1)
            .accessibilityLabel(label).accessibilityValue(value)
    }
}

struct PasswordInput: View {
    let placeholder: String
    @Binding var text: String
    @State private var visible = false
    @FocusState private var focus: Bool

    var body: some View {
        HStack(spacing: Space.s) {
            Group {
                if visible { TextField(placeholder, text: $text) } else { SecureField(placeholder, text: $text) }
            }
            .textContentType(.password)
            .focused($focus)
            Button {
                visible.toggle()
                focus = true
            } label: {
                Image(systemName: visible ? "eye.slash" : "eye").foregroundStyle(AppPalette.inkMuted)
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(visible ? "Ẩn mật khẩu" : "Hiện mật khẩu")
            .accessibilityLabel(visible ? "Ẩn mật khẩu" : "Hiện mật khẩu")
            .padding(.trailing, -Space.s)
        }
        .fieldChrome(focused: focus)
    }
}

/// Search inside a page.
struct SearchInput: View {
    let label: String
    let prompt: String
    @Binding var text: String
    @FocusState private var focus: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(AppPalette.inkMuted)
                .accessibilityHidden(true)
            TextField(label, text: $text, prompt: Text(prompt)).focused($focus)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(AppPalette.inkMuted)
                        .frame(width: 24, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Xóa tìm kiếm").accessibilityLabel("Xóa tìm kiếm")
                .padding(.trailing, -6)
            }
        }
        .fieldChrome(focused: focus)
    }
}
