import SwiftUI
import AppKit

/// Commands typed after "/" in the chat field: toggles, answer depth and quick actions, without the mouse.
/// French and English names are both accepted, accents optional (`/débat`, `/debat`, `/debate`).
enum SlashCommand: String, CaseIterable, Identifiable {
    case new, web, terminal, browser, quick, verified, debate, ephemeral, image, summarize, rephrase, translate, explain, debug

    var id: String { rawValue }

    private var french: String {
        switch self {
        case .new: "nouveau"
        case .web: "web"
        case .terminal: "terminal"
        case .browser: "navigateur"
        case .quick: "rapide"
        case .verified: "verifie"
        case .debate: "debat"
        case .ephemeral: "ephemere"
        case .image: "image"
        case .summarize: "resumer"
        case .rephrase: "reformuler"
        case .translate: "traduire"
        case .explain: "expliquer"
        case .debug: "deboguer"
        }
    }

    private var aliases: [String] {
        var names = [rawValue, french]
        switch self {
        case .ephemeral: names += ["private", "prive", "privee"]
        case .summarize: names += ["resume"]
        case .terminal: names += ["term", "shell"]
        case .browser: names += ["chrome", "computer", "ordinateur"]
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
        case .browser: L("Browser on or off")
        case .quick: L("Quick answer")
        case .verified: L("Verified answer")
        case .debate: L("Debate between Claude and Codex")
        case .ephemeral: L("Ephemeral conversation")
        case .image: L("Create an image with Codex")
        case .summarize, .rephrase, .translate, .explain, .debug: String(format: L("%@ the text or the clipboard"), action!.title)
        }
    }

    var symbol: String {
        switch self {
        case .new: "square.and.pencil"
        case .web: "globe"
        case .terminal: "terminal"
        case .browser: "macwindow.and.cursorarrow"
        case .quick: "hare"
        case .verified: "checkmark.seal"
        case .debate: "person.2.wave.2"
        case .ephemeral: "notch.ephemeral"
        case .image: "photo.badge.plus"
        case .summarize, .rephrase, .translate, .explain, .debug: action!.symbol
        }
    }

    var action: AIAction? {
        switch self {
        case .summarize: .summarize
        case .rephrase: .rephrase
        case .translate: .translate
        case .explain: .explain
        case .debug: .debug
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

/// Saved conversations grouped as in ChatGPT or Claude: pinned, projects, then today, yesterday, previous 7 days, older.
/// Projects exist in the interface only. A folded project keeps its header and hides its conversations.
enum HistorySections {
    struct Section {
        let title: String
        let project: String?
        let count: Int
        let items: [SavedConversation]
    }

    static func group(_ saved: [SavedConversation], collapsed: Set<String> = [], now: Date = Date()) -> [Section] {
        let calendar = Calendar.current
        var pinned: [SavedConversation] = [], today: [SavedConversation] = [], yesterday: [SavedConversation] = []
        var week: [SavedConversation] = [], older: [SavedConversation] = []
        var projects: [String: [SavedConversation]] = [:]
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: now)) ?? now
        for c in saved.sorted(by: { $0.date > $1.date }) {
            if c.pinned == true { pinned.append(c) }
            else if let project = c.project { projects[project, default: []].append(c) }
            else if calendar.isDateInToday(c.date) { today.append(c) }
            else if calendar.isDateInYesterday(c.date) { yesterday.append(c) }
            else if c.date >= weekAgo { week.append(c) }
            else { older.append(c) }
        }
        var sections = [Section(title: L("Favorites"), project: nil, count: pinned.count, items: pinned)]
        for name in projects.keys.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
            let items = projects[name]!
            sections.append(Section(title: name, project: name, count: items.count, items: collapsed.contains(name) ? [] : items))
        }
        sections += [(L("Today"), today), (L("Yesterday"), yesterday), (L("Previous 7 days"), week), (L("Older"), older)]
            .map { Section(title: $0.0, project: nil, count: $0.1.count, items: $0.1) }
        return sections.filter { $0.count > 0 }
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
    /// "Ask about it": the clipboard is attached to the next message and the field gets the focus.
    var onClipboardAsk: (() -> Void)? = nil
    @State private var renaming: UUID?
    @State private var renameText = ""
    @State private var hovered: String?
    @FocusState private var renameFocused: Bool
    /// Conversation whose deletion waits for confirmation (list of what it left on the Mac).
    @State private var deleting: SavedConversation?
    @AppStorage(UIMode.key) private var uiMode = UIMode.simple
    /// Project whose deletion waits for confirmation.
    @State private var deletingProject: String?
    /// Project whose instructions are being edited.
    @State private var editingInstructions: String?
    @State private var instructionsText = ""
    /// Conversation getting a new project name (inline field).
    @State private var projectFor: UUID?
    @State private var projectText = ""


    var body: some View {
      VStack(spacing: 0) {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    if query.isEmpty {
                        homeTop
                        if chat.saved.isEmpty {
                            EmptyChat()
                        } else {
                            conversationsTitle.padding(.horizontal, 14).padding(.top, 10)
                            ForEach(sections, id: \.key) { section in
                                if let project = section.project { projectHeader(project, count: section.count) }
                                else { sectionHeader(section.title) }
                                ForEach(Array(section.items.enumerated()), id: \.element.id) { i, c in
                                    row(.conversation(c, excerpt: nil), index: section.start + i)
                                }
                            }
                        }
                    } else if items.isEmpty {
                        Text(L("No matching conversation or command"))
                            .font(.system(size: 11)).foregroundStyle(.ink.opacity(0.5)).padding(.horizontal, 14)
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
        .overlay {
            if let project = editingInstructions {
                ZStack {
                    Rectangle().fill(.islandBackground.opacity(0.7)).onTapGesture { editingInstructions = nil }
                    VStack(alignment: .leading, spacing: 10) {
                        Label(String(format: L("Instructions of « %@ »"), project), systemImage: "doc.text")
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(.ink)
                        Text(L("Context, rules and references given to Claude and Codex at the start of each conversation of this project."))
                            .font(.system(size: 11)).foregroundStyle(.ink.opacity(0.6)).fixedSize(horizontal: false, vertical: true)
                        TextEditor(text: $instructionsText)
                            .font(.system(size: 12.5)).scrollContentBackground(.hidden)
                            .padding(8).frame(height: 180)
                            .background(RoundedRectangle(cornerRadius: 10).fill(.inset))
                        HStack {
                            Spacer()
                            Button(L("Cancel")) { editingInstructions = nil }.keyboardShortcut(.cancelAction)
                            Button(L("Save")) {
                                chat.setInstructions(instructionsText, for: project)
                                editingInstructions = nil
                            }
                            .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(16).frame(maxWidth: 480)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.islandBackground))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.ink.opacity(0.12), lineWidth: 1))
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
                    .padding(16)
                }
            } else if let project = deletingProject {
                ZStack {
                    Rectangle().fill(.islandBackground.opacity(0.7)).onTapGesture { deletingProject = nil }
                    DeleteProjectSheet(project: project, chat: chat) {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { deletingProject = nil }
                    }
                    .padding(16)
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
                }
            } else if let deleting {
                ZStack {
                    Rectangle().fill(.islandBackground.opacity(0.7)).onTapGesture { self.deleting = nil }
                    DeleteConversationSheet(conversation: deleting, chat: chat) {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { self.deleting = nil }
                    }
                    .padding(16)
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
                }
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.9), value: deleting?.id)
        .animation(.spring(response: 0.3, dampingFraction: 0.9), value: deletingProject)
    }

    /// What to pick up, from the most likely to the least: a suggestion, the agents at work, the clipboard, the last
    /// conversations as cards, the pinned visuals. Blocks with nothing to show are left out.
    @ViewBuilder private var homeTop: some View {
        let recent = Array(chat.saved.sorted { ($0.pinned == true ? 1 : 0, $0.date) > ($1.pinned == true ? 1 : 0, $1.date) }.prefix(3))
        VStack(alignment: .leading, spacing: 16) {
            if let last = chat.saved.max(by: { $0.date < $1.date }) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        SuggestionChip(symbol: "arrow.uturn.backward", title: String(format: L("Resume « %@ »"), last.title)) {
                            onActivate(.conversation(last, excerpt: nil))
                        }
                        if let project = last.project {
                            SuggestionChip(symbol: "folder.badge.plus", title: String(format: L("New chat in « %@ »"), project),
                                           tint: .notchSecondary) { chat.newConversation(inProject: project) }
                        }
                    }
                }
            }
            if let store = chat.store { AgentSessionsView(store: store, compact: uiMode == .simple) }
            ClipboardCard(onAction: { action in
                if let text = ClipboardWatcher.shared.text { chat.apply(action, to: text); ClipboardWatcher.shared.dismiss() }
            }, onAsk: {
                if let image = ClipboardWatcher.shared.imageURL { chat.droppedFiles.append(image); ClipboardWatcher.shared.dismiss() }
                else { onClipboardAsk?() }
            }, onImageAction: { action, url in
                chat.send(action.prompt, attachClipboard: false, attachments: [url])
                ClipboardWatcher.shared.dismiss()
            }, compact: uiMode == .simple)
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(L("Resume"), symbol: "clock.arrow.circlepath")
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(recent) { c in ResumeCard(conversation: c) { onActivate(.conversation(c, excerpt: nil)) } }
                    }
                }
            }
            PinnedStrip(chat: chat)
        }
        .padding(.horizontal, 14).padding(.top, 4)
    }

    /// The list's title, with what applies to all conversations: the knowledge graph and the organization.
    private var conversationsTitle: some View {
        SectionTitle(title: L("Conversations"), symbol: "bubble.left.and.bubble.right") {
            HStack(spacing: 10) {
                if Knowledge.enabled { KnowledgeHomeMenu(chat: chat) }
                if uiMode == .advanced { organizeMenu }
            }
        }
    }

    /// Sections with the index of their first row, in the same order as the flat list used by the keyboard.
    private var sections: [(key: String, title: String, project: String?, count: Int, start: Int, items: [SavedConversation])] {
        var start = 0
        return HistorySections.group(chat.saved, collapsed: chat.collapsedProjects).map { section in
            defer { start += section.items.count }
            return ((section.project.map { "project:" + $0 } ?? section.title), section.title, section.project, section.count, start, section.items)
        }
    }

    /// Automatic organization into projects (interface only), the auto mode for new chats, and undo.
    private var organizeMenu: some View {
        HStack(spacing: 6) {
            if chat.organizing {
                ProgressView().controlSize(.mini)
                Text(L("Organizing…")).font(.system(size: 10.5))
            }
            Menu {
                Button(L("Organize into projects now")) { chat.organizeAutomatically() }
                Toggle(L("Auto-organize new chats"), isOn: $chat.autoOrganize)
                Button(L("Generate missing titles")) { chat.retitleOlderConversations() }
                    .disabled(!chat.canRetitleHistory)
                if chat.organizeUndo != nil { Divider(); Button(L("Undo organization")) { chat.undoOrganize() } }
            } label: {
                Label(L("Organize"), systemImage: "folder.badge.gearshape").font(.system(size: 10.5, weight: .semibold))
            }
            .menuStyle(.borderlessButton).fixedSize()
            .help(L("Group your chats by project, in Notch only (no files are moved)"))
        }
    }

    private func projectHeader(_ name: String, count: Int) -> some View {
        let folded = chat.collapsedProjects.contains(name)
        return Button { withAnimation(.easeOut(duration: 0.15)) { chat.toggleProjectFolded(name) } } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                    .rotationEffect(.degrees(folded ? 0 : 90))
                Image(systemName: folded ? "folder" : "folder.fill").foregroundStyle(Color.notchAccent.opacity(0.85))
                Text(name).font(.system(size: 12, weight: .semibold)).foregroundStyle(.ink.opacity(0.85)).lineLimit(1)
                Text("\(count)").font(.system(size: 10, weight: .medium)).foregroundStyle(.ink.opacity(0.45))
                if chat.projectInstructions[name] != nil {
                    Image(systemName: "doc.text").font(.system(size: 10)).foregroundStyle(.ink.opacity(0.45))
                        .help(L("This project has instructions"))
                }
                Spacer()
                if hovered == "project:" + name {
                    Button { deletingProject = name } label: { Image(systemName: "trash").font(.system(size: 12)) }
                        .buttonStyle(.notch).foregroundStyle(.ink.opacity(0.6))
                        .help(L("Delete the project…")).accessibilityLabel(L("Delete the project…"))
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.notch)
        .foregroundStyle(.ink.opacity(0.6))
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.ink.opacity(hovered == "project:" + name ? 0.06 : 0.0001)))
        .padding(.horizontal, 6).padding(.top, 6)
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.15)) {
                if inside { hovered = "project:" + name } else if hovered == "project:" + name { hovered = nil }
            }
        }
        .contextMenu {
            Button(L("New chat in this project")) { chat.newConversation(inProject: name) }
            Button(chat.projectInstructions[name] == nil ? L("Add project instructions…") : L("Edit project instructions…")) {
                instructionsText = chat.projectInstructions[name] ?? ""
                editingInstructions = name
            }
            Divider()
            Button(L("Ungroup only")) { chat.ungroupProject(name) }
            Divider()
            Button(L("Delete the project…"), role: .destructive) { deletingProject = name }
        }
        .accessibilityLabel(name)
        .accessibilityValue(folded ? L("Folded") : L("Open"))
    }

    private func sectionHeader(_ title: String) -> some View {
        SectionTitle(title).padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 2)
    }

    @ViewBuilder private func row(_ item: PaletteItem, index: Int) -> some View {
        let selected = selection == index
        Group {
            switch item {
            case .ask(let text):
                line(symbol: "return", title: String(format: L("Ask “%@”"), text), detail: nil, trailing: "↩", selected: selected,
                     hover: hovered == item.id)
                    .onTapGesture { onActivate(item) }
            case .command(let command):
                line(symbol: command.symbol, title: command.name, detail: command.title, trailing: nil, selected: selected,
                     hover: hovered == item.id)
                    .onTapGesture { onActivate(item) }
            case .conversation(let c, let excerpt):
                conversationRow(c, excerpt: excerpt, selected: selected)
            }
        }
        .onHover { inside in
            if inside { hovered = item.id } else if hovered == item.id { hovered = nil }
        }
        .id(item.id)
    }

    @ViewBuilder private func conversationRow(_ c: SavedConversation, excerpt: String?, selected: Bool) -> some View {
        if projectFor == c.id {
            TextField(L("New project name"), text: $projectText)
                .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(.ink)
                .focused($renameFocused)
                .onSubmit { chat.setProject(c.id, to: projectText); projectFor = nil }
                .onExitCommand { projectFor = nil }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 7).fill(.ink.opacity(0.14)))
                .padding(.horizontal, 8)
                .onAppear { renameFocused = true }
        } else if renaming == c.id {
            TextField(L("Title"), text: $renameText)
                .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(.ink)
                .focused($renameFocused)
                .onSubmit { chat.rename(c.id, to: renameText); renaming = nil }
                .onExitCommand { renaming = nil }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 7).fill(.ink.opacity(0.14)))
                .padding(.horizontal, 8)
                .onAppear { renameFocused = true }
        } else {
            // The date and the agent right under the title (not at the far end of the row); actions on hover.
            line(symbol: c.pinned == true ? "star.fill" : "bubble.left", title: c.title,
                 detail: excerpt ?? Self.detail(c), trailing: nil, selected: selected,
                 hover: hovered == c.id.uuidString) {
                if hovered == c.id.uuidString {
                    HStack(spacing: 8) {
                        smallButton(c.pinned == true ? "star.slash" : "star", c.pinned == true ? L("Remove from favorites") : L("Add to favorites")) { chat.togglePin(c.id) }
                        smallButton("pencil", L("Rename")) { renameText = c.title; renaming = c.id }
                        smallButton("trash", L("Delete")) { deleting = c }
                    }
                }
            }
            .help(Self.toolsHelp(c))
            .onTapGesture { onActivate(.conversation(c, excerpt: excerpt)) }
            .onHover { hovered = $0 ? c.id.uuidString : (hovered == c.id.uuidString ? nil : hovered) }
            .contextMenu {
                Button(c.pinned == true ? L("Remove from favorites") : L("Add to favorites")) { chat.togglePin(c.id) }
                Button(L("Rename")) { renameText = c.title; renaming = c.id }
                Menu(L("Move to project")) {
                    ForEach(chat.projects.filter { $0 != c.project }, id: \.self) { name in
                        Button(name) { chat.setProject(c.id, to: name) }
                    }
                    if !chat.projects.isEmpty { Divider() }
                    Button(L("New project…")) { projectText = ""; projectFor = c.id }
                    if c.project != nil { Button(L("Remove from project")) { chat.setProject(c.id, to: nil) } }
                }
                Divider()
                Button(L("Delete…"), role: .destructive) { deleting = c }
            }
        }
    }

    private func line(symbol: String, title: String, detail: String?, trailing: String?, selected: Bool, hover: Bool = false,
                      @ViewBuilder accessory: () -> some View = { EmptyView() }) -> some View {
        HStack(spacing: 8) {
            ChatIcon(name: symbol, size: 12).frame(width: 16).foregroundStyle(.ink.opacity(0.6))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1).foregroundStyle(.ink.opacity(0.92))
                if let detail {
                    Text(detail).lineLimit(2).font(.system(size: 10)).foregroundStyle(.ink.opacity(0.5))
                }
            }
            Spacer(minLength: 6)
            accessory()
            if let trailing {
                Text(trailing).font(.system(size: 10)).foregroundStyle(.ink.opacity(0.45))
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 10).padding(.vertical, 6)
        // Hover as in the Claude and ChatGPT sidebars: a soft highlight that fades in and out.
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(.ink.opacity(selected ? 0.16 : hover ? 0.08 : 0.0001)))
        .animation(.easeOut(duration: Motion.reduced ? 0 : 0.15), value: hover)
        .contentShape(Rectangle())
        .padding(.horizontal, 8)
    }

    private func smallButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 11)) }
            .buttonStyle(.notch).foregroundStyle(.ink.opacity(0.7))
            .help(help).accessibilityLabel(help)
    }

    /// "10:42 · Codex", or "29 Nov · Claude Code": under a conversation's title.
    static func detail(_ c: SavedConversation) -> String {
        [time(c.date), AIAgent(rawValue: c.agent)?.title].compactMap { $0 }.joined(separator: " · ")
    }

    /// The tools a conversation used, in its tooltip (they no longer crowd the row).
    static func toolsHelp(_ c: SavedConversation) -> String {
        let kinds = ToolKindsCache.kinds(c)
        return kinds.isEmpty ? c.title : c.title + " — " + L("Tools used") + ": " + kinds.map { kind -> String in
            switch kind {
            case .search: L("Web"); case .page: L("Pages"); case .browser: L("Browser")
            case .command: L("Terminal"); case .file: L("Files"); case .other: L("Tools")
            }
        }.joined(separator: ", ")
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
                    ChatIcon(name: command.symbol, size: 12).frame(width: 16).foregroundStyle(.ink.opacity(0.6))
                    Text(command.name).foregroundStyle(.ink.opacity(0.92))
                    Text(command.title).foregroundStyle(.ink.opacity(0.5)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 11))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(.ink.opacity(selection == i ? 0.16 : 0.0001)))
                .contentShape(Rectangle())
                .onTapGesture { onPick(command) }
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 10).fill(.inset))
        .padding(.horizontal, 12)
    }
}

/// Kinds of tools each saved conversation used, computed once per version of the conversation: the history is
/// redrawn on every hover, and scanning every message each time made moving the mouse costly.
@MainActor
enum ToolKindsCache {
    private static var cache: [UUID: (stamp: Date, count: Int, kinds: [ToolsUsedView.Kind])] = [:]

    static func kinds(_ c: SavedConversation) -> [ToolsUsedView.Kind] {
        if let hit = cache[c.id], hit.stamp == c.date, hit.count == c.messages.count { return hit.kinds }
        let used = Set(c.messages.flatMap { ($0.tools ?? []).map(ToolsUsedView.Kind.of) })
        let kinds = ToolsUsedView.Kind.allCases.filter(used.contains)
        cache[c.id] = (c.date, c.messages.count, kinds)
        return kinds
    }
}

/// A conversation to pick up: its title, where it is from, and the start of the last answer.
struct ResumeCard: View {
    /// The start of an answer as plain words: no code blocks, Markdown marks or link addresses.
    static func preview(_ text: String) -> String {
        var t = text.replacing(#/```[\s\S]*?(```|$)/#, with: " ")
        t = t.replacing(#/\[([^\]]*)\]\([^)]*\)/#) { String($0.output.1) }
        t = t.replacing(#/[#*_`>|]+/#, with: "")
        return t.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(220).description
    }

    let conversation: SavedConversation
    let open: () -> Void
    @State private var hovered = false

    var body: some View {
        let c = conversation
        let last = c.messages.last { $0.role == .assistant && !$0.text.isEmpty }?.text
        Button(action: open) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    if c.pinned == true { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(Color.notchAccent) }
                    Text(c.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.ink).lineLimit(2)
                }
                if let last {
                    Text(Self.preview(last)).font(.system(size: 11)).foregroundStyle(.ink.opacity(0.55)).lineLimit(2)
                }
                Spacer(minLength: 0)
                HStack(spacing: 5) {
                    if let agent = AIAgent(rawValue: c.agent), let icon = AppIcons.icon(agent.appBundle) {
                        Image(nsImage: icon).resizable().frame(width: 12, height: 12)
                    }
                    Text([c.project, HomePalette.time(c.date)].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 10.5)).foregroundStyle(.ink.opacity(0.45)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
            .padding(10)
            .card(hovered: hovered)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel(c.title)
    }
}

/// Above the home's field: a greeting by time of day and what Notch is for, in one line each.
struct HomeGreeting: View {
    var body: some View {
        let hour = Calendar.current.component(.hour, from: Date())
        VStack(spacing: 3) {
            Text(hour < 5 || hour >= 18 ? L("Good evening") : L("Hello"))
                .font(.system(size: 20, weight: .semibold)).foregroundStyle(.ink)
            Text(L("Ask Claude Code and Codex, or pick up where you left off."))
                .font(.system(size: 12)).foregroundStyle(.ink.opacity(0.55))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
    }
}
