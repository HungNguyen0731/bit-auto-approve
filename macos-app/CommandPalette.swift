import SwiftUI

struct AppCommand: Identifiable {
    let title: String
    let group: String
    let symbol: String
    var keys = ""
    let run: () -> Void
    var id: String { group + title }
}

/// ⌘K: type to filter, arrows to move, Return to run, Escape to close.
struct CommandPalette: View {
    let commands: [AppCommand]
    let close: () -> Void
    @State private var query = ""
    @State private var selected = 0
    @State private var shown = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool

    private var matches: [AppCommand] {
        let words = Self.plain(query).split(separator: " ")
        return commands.filter { command in
            let title = Self.plain(command.title)
            return words.allSatisfy { title.contains($0) }
        }
    }

    /// Typing without Vietnamese marks finds the same commands.
    private static func plain(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "đ", with: "d").folding(options: .diacriticInsensitive, locale: nil)
    }

    var body: some View {
        let matches = matches
        ZStack(alignment: .top) {
            AppPalette.scrim.opacity(scheme == .dark ? 0.50 : 0.28).contentShape(Rectangle()).onTapGesture(perform: close)
                .accessibilityLabel("Đóng").accessibilityAddTraits(.isButton)
            VStack(spacing: 0) {
                HStack(spacing: Space.m) {
                    Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium))
                        .foregroundStyle(AppPalette.blue).frame(width: 20).accessibilityHidden(true)
                    TextField("Tìm trang hoặc thao tác…", text: $query)
                        .textFieldStyle(.plain).font(.system(size: 16)).focused($focused)
                        .onSubmit { run(matches) }
                    KeyHint(keys: "esc")
                }
                .padding(.leading, 22).padding(.trailing, Space.l).frame(height: 52)
                Hairline()
                if matches.isEmpty {
                    Text("Không có kết quả cho “\(query)”").foregroundStyle(AppPalette.inkMuted)
                        .frame(maxWidth: .infinity).padding(Space.xxl)
                } else {
                    results(matches)
                }
                Hairline()
                HStack(spacing: 6) {
                    KeyHint(keys: "↑↓")
                    Text("Chọn")
                    KeyHint(keys: "↩").padding(.leading, Space.s)
                    Text("Mở")
                    Spacer(minLength: 0)
                }
                .font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
                .padding(.horizontal, Space.l).frame(height: 32)
                .accessibilityHidden(true)
            }
            .frame(width: 580)
            .background(AppPalette.raised)
            .clipShape(RoundedRectangle(cornerRadius: Radius.band, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.band, style: .continuous).strokeBorder(AppPalette.controlEdge))
            .shadow(color: .black.opacity(scheme == .dark ? 0.38 : 0.18), radius: 24, y: 10)
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : -6)
            .padding(.top, 72)
            .accessibilityAddTraits(.isModal)
        }
        .onAppear {
            focused = true
            withAnimation(Motion.fade) { shown = true }
        }
        .onChange(of: query) { selected = 0 }
        .onKeyPress(.downArrow) { move(1, matches.count) }
        .onKeyPress(.upArrow) { move(-1, matches.count) }
        .onExitCommand(perform: close)
    }

    private func results(_ matches: [AppCommand]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(matches.enumerated()), id: \.element.id) { index, command in
                        if index == 0 || matches[index - 1].group != command.group {
                            Text(command.group).font(.system(size: 12, weight: .medium)).foregroundStyle(AppPalette.inkMuted)
                                .padding(.leading, Space.m).padding(.top, index == 0 ? 0 : Space.s).frame(minHeight: 24, alignment: .bottomLeading)
                                .padding(.bottom, Space.xxs)
                                .accessibilityAddTraits(.isHeader)
                        }
                        Button { close(); command.run() } label: { row(command, active: index == selected) }
                            .buttonStyle(.plain)
                            .onHover { if $0 { selected = index } }
                            .accessibilityAddTraits(index == selected ? .isSelected : [])
                            .id(index)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
            }
            .frame(maxHeight: 448)
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: selected) { proxy.scrollTo(selected) }
        }
    }

    private func row(_ command: AppCommand, active: Bool) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: command.symbol).font(.system(size: 14, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? AppPalette.blue : AppPalette.inkMuted).frame(width: 20).accessibilityHidden(true)
            Text(command.title).fontWeight(active ? .semibold : .regular)
            Spacer(minLength: 0)
            if !command.keys.isEmpty { KeyHint(keys: command.keys) }
        }
        .padding(.horizontal, Space.m).frame(height: 32)
        .background(active ? AppPalette.selected : .clear, in: RoundedRectangle(cornerRadius: Radius.selection, style: .continuous))
        .overlay(alignment: .leading) {
            Capsule().fill(AppPalette.blue).frame(width: 3, height: 18).padding(.leading, 3).opacity(active ? 1 : 0)
        }
        .contentShape(Rectangle())
    }

    private func move(_ step: Int, _ count: Int) -> KeyPress.Result {
        guard count > 0 else { return .handled }
        selected = (selected + step + count) % count
        return .handled
    }

    private func run(_ matches: [AppCommand]) {
        guard matches.indices.contains(selected) else { return }
        close()
        matches[selected].run()
    }
}
