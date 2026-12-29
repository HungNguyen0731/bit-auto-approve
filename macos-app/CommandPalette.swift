import SwiftUI

struct AppCommand: Identifiable {
    let title: String
    let group: String
    let symbol: String
    var keys = ""
    /// The command this recent entry stands for.
    var source: String?
    let run: () -> Void
    var id: String { group + title }
}

/// ⌘K: type to filter, arrows to move, Return to run, Escape to close.
struct CommandPalette: View {
    let commands: [AppCommand]
    let close: () -> Void
    @State private var query = ""
    /// Ids of the last commands run, newest first.
    @AppStorage("recentCommands") private var recent = ""
    @State private var selected = 0
    @State private var shown = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool

    private var matches: [AppCommand] {
        let words = Self.plain(query).split(separator: " ")
        if words.isEmpty { return recentCommands + commands }
        return commands.filter { command in
            let title = Self.plain(command.title)
            return words.allSatisfy { title.contains($0) }
        }
    }

    private var recentCommands: [AppCommand] {
        recent.split(separator: "\n").compactMap { id in commands.first { $0.id == id } }
            .map { AppCommand(title: $0.title, group: "Dùng gần đây", symbol: $0.symbol, keys: $0.keys, source: $0.id, run: $0.run) }
    }

    /// Closing first lets a command open its own sheet or confirmation.
    private func perform(_ command: AppCommand) {
        let id = command.source ?? command.id
        recent = ([id] + recent.split(separator: "\n").map(String.init).filter { $0 != id }).prefix(3).joined(separator: "\n")
        close()
        command.run()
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
                    VStack(spacing: Space.m) {
                        Illustration(art: .noResults, tone: .neutral)
                        Text("Không có kết quả cho “\(query)”").font(GPType.section).lineLimit(2).multilineTextAlignment(.center)
                        Text("Thử tên trang, tên account hoặc thao tác. Gõ không dấu cũng được.").foregroundStyle(AppPalette.inkMuted)
                    }
                    .frame(maxWidth: .infinity).padding(Space.xl)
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
            .glassPanel(Radius.band)
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown || reduceMotion ? 1 : 0.98, anchor: .top)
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
                        Button { perform(command) } label: { row(command, active: index == selected) }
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
        .padding(.horizontal, Space.m).frame(height: 36)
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
        perform(matches[selected])
    }
}
