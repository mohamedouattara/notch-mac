import SwiftUI
import AppKit

/// Commands typed after "/" in the chat field: toggles, answer depth and quick actions, without the mouse.
/// French and English names are both accepted, accents optional (`/débat`, `/debat`, `/debate`).
enum SlashCommand: String, CaseIterable, Identifiable {
    case new, web, terminal, quick, verified, debate, ephemeral, image, summarize, rephrase, translate, explain

    var id: String { rawValue }

    private var french: String {
        switch self {
        case .new: "nouveau"
        case .web: "web"
        case .terminal: "terminal"
        case .quick: "rapide"
        case .verified: "verifie"
        case .debate: "debat"
        case .ephemeral: "ephemere"
        case .image: "image"
        case .summarize: "resumer"
        case .rephrase: "reformuler"
        case .translate: "traduire"
        case .explain: "expliquer"
        }
    }

    private var aliases: [String] {
        var names = [rawValue, french]
        switch self {
        case .ephemeral: names += ["private", "prive", "privee"]
        case .summarize: names += ["resume"]
        case .terminal: names += ["term", "shell"]
        default: break
        }
        return names
    }

    /// Name shown in the interface language, with its slash.
    var name: String { "/" + (AppLanguage.resolved == .fr ? french : rawValue) }

    var title: String {
        switch self {
        case .new: L("New conversation")
        case .web: L("Web on or off")
        case .terminal: L("Terminal on or off")
        case .quick: L("Quick answer")
        case .verified: L("Verified answer")
        case .debate: L("Debate between Claude and Codex")
        case .ephemeral: L("Ephemeral conversation")
        case .image: L("Create an image with Codex")
        case .summarize, .rephrase, .translate, .explain: String(format: L("%@ the text or the clipboard"), action!.title)
        }
    }

    var symbol: String {
        switch self {
        case .new: "square.and.pencil"
        case .web: "globe"
        case .terminal: "terminal"
        case .quick: "hare"
        case .verified: "checkmark.seal"
        case .debate: "person.2.wave.2"
        case .ephemeral: "eye.slash"
        case .image: "photo.badge.plus"
        case .summarize, .rephrase, .translate, .explain: action!.symbol
        }
    }

    var action: AIAction? {
        switch self {
        case .summarize: .summarize
        case .rephrase: .rephrase
        case .translate: .translate
        case .explain: .explain
        default: nil
        }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Commands whose name starts with `prefix` (without the slash).
    static func matching(_ prefix: String) -> [SlashCommand] {
        let p = fold(prefix)
        return allCases.filter { $0.aliases.contains { $0.hasPrefix(p) } }
    }

    /// "/traduire Bonjour" → (.translate, "Bonjour"). Nil when the first word is not a known command.
    static func parse(_ text: String) -> (command: SlashCommand, rest: String)? {
        guard text.hasPrefix("/") else { return nil }
        let body = text.dropFirst()
        let word = body.prefix { !$0.isWhitespace }
        let rest = body.dropFirst(word.count).trimmingCharacters(in: .whitespacesAndNewlines)
        let token = fold(String(word))
        guard let command = allCases.first(where: { $0.aliases.contains(token) }) else { return nil }
        return (command, rest)
    }
}

/// One line of the palette: ask the question, open a saved conversation, or run a command.
enum PaletteItem: Identifiable {
    case ask(String)
    case conversation(SavedConversation, excerpt: String?)
    case command(SlashCommand)

    var id: String {
        switch self {
        case .ask: "ask"
        case .conversation(let c, _): c.id.uuidString
        case .command(let c): "command-" + c.rawValue
        }
    }
}

/// Saved conversations grouped as in ChatGPT or Claude: pinned, today, yesterday, previous 7 days, older.
enum HistorySections {
    static func group(_ saved: [SavedConversation], now: Date = Date()) -> [(title: String, items: [SavedConversation])] {
        let calendar = Calendar.current
        var pinned: [SavedConversation] = [], today: [SavedConversation] = [], yesterday: [SavedConversation] = []
        var week: [SavedConversation] = [], older: [SavedConversation] = []
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: now)) ?? now
        for c in saved.sorted(by: { $0.date > $1.date }) {
            if c.pinned == true { pinned.append(c) }
            else if calendar.isDateInToday(c.date) { today.append(c) }
            else if calendar.isDateInYesterday(c.date) { yesterday.append(c) }
            else if c.date >= weekAgo { week.append(c) }
            else { older.append(c) }
        }
        return [(L("Pinned"), pinned), (L("Today"), today), (L("Yesterday"), yesterday),
                (L("Previous 7 days"), week), (L("Older"), older)].filter { !$0.items.isEmpty }
    }
}

/// Home of the chat: commands at hand, then the history, filtered live by what you type.
struct HomePalette: View {
    @ObservedObject var chat: ChatSession
    let query: String
    let items: [PaletteItem]
    let selection: Int?
    let onActivate: (PaletteItem) -> Void
    let onCommand: (SlashCommand) -> Void
    @State private var renaming: UUID?
    @State private var renameText = ""
    @State private var hovered: String?
    @FocusState private var renameFocused: Bool

    private static let shortcuts: [SlashCommand] = [.terminal, .web, .debate, .ephemeral, .summarize, .translate]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    if query.isEmpty {
                        shortcutChips.padding(.bottom, 6)
                        if chat.saved.isEmpty {
                            EmptyChat()
                        } else {
                            ForEach(sections, id: \.title) { section in
                                sectionHeader(section.title)
                                ForEach(Array(section.items.enumerated()), id: \.element.id) { i, c in
                                    row(.conversation(c, excerpt: nil), index: section.start + i)
                                }
                            }
                        }
                    } else if items.isEmpty {
                        Text(L("No matching conversation or command"))
                            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)).padding(.horizontal, 14)
                    } else {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, item in row(item, index: i) }
                    }
                }
                .padding(.vertical, 4)
            }
            .onChange(of: selection) { _, index in
                guard let index, items.indices.contains(index) else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(items[index].id) }
            }
        }
    }

    /// Sections with the index of their first row, in the same order as the flat list used by the keyboard.
    private var sections: [(title: String, start: Int, items: [SavedConversation])] {
        var start = 0
        return HistorySections.group(chat.saved).map { section in
            defer { start += section.items.count }
            return (section.title, start, section.items)
        }
    }

    private var shortcutChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 6) {
            ForEach(Self.shortcuts) { command in
                Button { onCommand(command) } label: {
                    Label(command.name, systemImage: active(command) ? command.symbol + ".fill" : command.symbol)
                        .labelStyle(.titleAndIcon)
                        .lineLimit(1).fixedSize()
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(active(command) ? Color(nsColor: .controlAccentColor) : .white.opacity(0.75))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help(command.title)
            }
        }
        .padding(.horizontal, 12)
        }
    }

    private func active(_ command: SlashCommand) -> Bool {
        switch command {
        case .terminal: chat.terminalAccess
        case .web: chat.webAccess
        case .debate: chat.depth == .debate
        case .ephemeral: !chat.kept
        default: false
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.45))
            .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 2)
    }

    @ViewBuilder private func row(_ item: PaletteItem, index: Int) -> some View {
        let selected = selection == index
        Group {
            switch item {
            case .ask(let text):
                line(symbol: "return", title: String(format: L("Ask “%@”"), text), detail: nil, trailing: "↩", selected: selected)
                    .onTapGesture { onActivate(item) }
            case .command(let command):
                line(symbol: command.symbol, title: command.name, detail: command.title, trailing: nil, selected: selected)
                    .onTapGesture { onActivate(item) }
            case .conversation(let c, let excerpt):
                conversationRow(c, excerpt: excerpt, selected: selected)
            }
        }
        .id(item.id)
    }

    @ViewBuilder private func conversationRow(_ c: SavedConversation, excerpt: String?, selected: Bool) -> some View {
        if renaming == c.id {
            TextField(L("Title"), text: $renameText)
                .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(.white)
                .focused($renameFocused)
                .onSubmit { chat.rename(c.id, to: renameText); renaming = nil }
                .onExitCommand { renaming = nil }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(0.14)))
                .padding(.horizontal, 8)
                .onAppear { renameFocused = true }
        } else {
            line(symbol: c.pinned == true ? "pin.fill" : "bubble.left", title: c.title, detail: excerpt,
                 trailing: hovered == c.id.uuidString ? nil : Self.time(c.date), selected: selected) {
                if hovered == c.id.uuidString {
                    HStack(spacing: 8) {
                        smallButton(c.pinned == true ? "pin.slash" : "pin", c.pinned == true ? L("Unpin") : L("Pin")) { chat.togglePin(c.id) }
                        smallButton("pencil", L("Rename")) { renameText = c.title; renaming = c.id }
                        smallButton("trash", L("Delete")) { chat.deleteSaved(c.id) }
                    }
                }
            }
            .onTapGesture { onActivate(.conversation(c, excerpt: excerpt)) }
            .onHover { hovered = $0 ? c.id.uuidString : (hovered == c.id.uuidString ? nil : hovered) }
            .contextMenu {
                Button(c.pinned == true ? L("Unpin") : L("Pin")) { chat.togglePin(c.id) }
                Button(L("Rename")) { renameText = c.title; renaming = c.id }
                Divider()
                Button(L("Delete"), role: .destructive) { chat.deleteSaved(c.id) }
            }
        }
    }

    private func line(symbol: String, title: String, detail: String?, trailing: String?, selected: Bool,
                      @ViewBuilder accessory: () -> some View = { EmptyView() }) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 16).foregroundStyle(.white.opacity(0.6))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1).foregroundStyle(.white.opacity(0.92))
                if let detail {
                    Text(detail).lineLimit(2).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                }
            }
            Spacer(minLength: 6)
            accessory()
            if let trailing {
                Text(trailing).font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(selected ? 0.16 : 0.0001)))
        .contentShape(Rectangle())
        .padding(.horizontal, 8)
    }

    private func smallButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 11)) }
            .buttonStyle(.plain).foregroundStyle(.white.opacity(0.7))
            .help(help).accessibilityLabel(help)
    }

    /// 10:42 today, otherwise the day.
    static func time(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.day().month(.abbreviated))
    }
}

/// Commands proposed above the field while typing "/" in a conversation.
struct SlashSuggestions: View {
    let commands: [SlashCommand]
    let selection: Int?
    let onPick: (SlashCommand) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(commands.enumerated()), id: \.element.id) { i, command in
                HStack(spacing: 8) {
                    Image(systemName: command.symbol).frame(width: 16).foregroundStyle(.white.opacity(0.6))
                    Text(command.name).foregroundStyle(.white.opacity(0.92))
                    Text(command.title).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 11))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(selection == i ? 0.16 : 0.0001)))
                .contentShape(Rectangle())
                .onTapGesture { onPick(command) }
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 10).fill(.black.opacity(0.35)))
        .padding(.horizontal, 12)
    }
}
