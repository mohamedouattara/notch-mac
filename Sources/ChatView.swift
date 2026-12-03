import SwiftUI
import AppKit
import Carbon
import UniformTypeIdentifiers

/// Conversation dans l'île, à la façon de Messages : vos messages à droite, les réponses à gauche, au fil de l'eau.
struct ChatView: View {
    @ObservedObject var chat: ChatSession
    let onResize: (ChatResize) -> Void
    /// In its own window: no resize handle, and the header offers to attach it to the notch again.
    var detached = false
    @State private var draft = ""
    @State private var attach = false
    @State private var document: ChatDocument?
    @State private var fileLoading = false
    @State private var fileError: String?
    @State private var createImage = false
    /// Images waiting to be sent for analysis (dropped or chosen), four at most.
    @State private var pendingImages: [URL] = []
    @State private var dropTargeted = false
    /// The end of the conversation is in view (the arrow to the latest message shows otherwise).
    @State private var atBottom = true
    /// The message a pin led to, lit for a moment.
    @State private var highlighted: UUID?
    @State private var showPins = false
    @State private var showKnowledge = false
    @State private var showFiles = false
    /// The side chat beside the conversation.
    @State private var showSide = false
    /// Your message being rewritten, and the one waiting for the delete confirmation.
    @State private var editingMessage: UUID?
    @State private var editText = ""
    @State private var deletingMessage: UUID?
    @State private var hoveredMessage: UUID?
    /// ⌘F: a word searched in the open conversation, and the match shown.
    @State private var finding = false
    @State private var findText = ""
    @State private var findIndex = 0
    @FocusState private var findFocused: Bool
    @ObservedObject private var pins = ChatPins.shared
    @State private var showUsage = false
    @State private var showSettings = false
    @State private var showModels = false
    /// Row chosen with ↑↓ in the palette or the "/" suggestions (nil: Return sends the draft).
    @State private var selection: Int?
    @FocusState private var focused: Bool
    /// Body size of the chat (⌘+ ⌘− ⌘0), 15 pt as in the Claude and ChatGPT apps.
    @AppStorage(ChatTypography.key) private var textSizeSetting = ChatTypography.standard
    private var textSize: CGFloat { CGFloat(ChatTypography.clamp(textSizeSetting)) }
    @AppStorage(ChatTypography.fontKey) private var font = ChatFont.system
    /// Read so the chat redraws in the new accent at once.
    @AppStorage(AccentChoice.key) private var accentChoice = AccentChoice.violet
    @AppStorage(AssistantMode.enabledKey) private var assistantOn = false
    @AppStorage(UIMode.key) private var uiMode = UIMode.simple
    @AppStorage(ChatTypography.widthKey) private var columnWidth = ChatWidth.standard
    @AppStorage(ChatTypography.bubbleKey) private var bubbleStyle = ChatBubbleStyle.neutral
    @AppStorage(IslandAppearance.key) private var appearance = IslandAppearance.system

    /// No message yet: the chat shows its home (search, history, commands) under the field.
    private var isHome: Bool { chat.messages.isEmpty }

    /// "/te" without a space yet: matching commands.
    private var slashCommands: [SlashCommand] {
        let text = draft.trimmingCharacters(in: .whitespaces)
        guard text.hasPrefix("/"), !text.contains(where: \.isWhitespace) else { return [] }
        return SlashCommand.matching(String(text.dropFirst()))
    }

    /// Rows reachable with the keyboard, in display order.
    private var paletteItems: [PaletteItem] {
        let commands = slashCommands
        if !commands.isEmpty || draft.hasPrefix("/") { return commands.map { .command($0) } }
        guard isHome else { return [] }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return HistorySections.group(chat.saved, collapsed: chat.collapsedProjects).flatMap(\.items).map { .conversation($0, excerpt: nil) } }
        return [.ask(text)] + chat.search(text).prefix(30).map { .conversation($0.conversation, excerpt: $0.excerpt) }
    }

    var body: some View {
        VStack(spacing: 8) {
            header
            ListeningBanner()
            if isHome {
                // Home: a greeting, the field, then what to pick up again — in the same centered column as a
                // conversation, so the eye never travels across the whole window.
                VStack(spacing: 10) {
                    if draft.isEmpty { HomeGreeting().transition(.opacity) }
                    inputBar
                    statusViews
                    HomePalette(chat: chat, query: draft.trimmingCharacters(in: .whitespacesAndNewlines), items: paletteItems,
                                selection: selection, onActivate: activate, onCommand: { run($0, rest: "") },
                                onClipboardAsk: { attach = true; focused = true; ClipboardWatcher.shared.dismiss() })
                }
                .frame(maxWidth: ChatTypography.columnWidth(textSize, columnWidth) + 24)
                .frame(maxWidth: .infinity)
                .animation(.easeOut(duration: 0.2), value: draft.isEmpty)
            } else {
                if finding { findBar }
                messageList
                    .environment(\.findTerm, finding ? findText.trimmingCharacters(in: .whitespaces) : "")
                    .overlay(alignment: .trailing) {
                        if showSide {
                            SideChatPanel(chat: chat) { withAnimation(.easeOut(duration: 0.2)) { showSide = false } }
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                // The composer follows the reading column (its text lines up with the messages), not the window.
                VStack(spacing: 8) {
                    statusViews
                    if !slashCommands.isEmpty {
                        SlashSuggestions(commands: slashCommands, selection: selection) { run($0, rest: "") }
                    }
                    queuedStrip
                    inputBar
                }
                .frame(maxWidth: ChatTypography.columnWidth(textSize, columnWidth) + 24)
                .frame(maxWidth: .infinity)
            }
        }
        .environment(\.chatTextSize, textSize)
        .environment(\.openURL, InlineLinks.openAction)
        .tint(Color.notchAccent)
        .fontDesign(font.design)
        .onDrop(of: [.fileURL, .image], isTargeted: $dropTargeted, perform: drop)
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.notchAccent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.islandBackground.opacity(0.85)))
                    .overlay {
                        Label(L("Drop to analyze"), systemImage: "arrow.down.doc")
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(.ink)
                    }
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: chat.droppedFiles) { _, files in
            guard !files.isEmpty else { return }
            chat.droppedFiles = []
            files.forEach(take)
        }
        .onChange(of: draft) { _, _ in selection = slashCommands.isEmpty ? nil : 0 }
        .onChange(of: isHome) { _, _ in selection = nil; focused = true }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: chat.approvals.first?.id)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: chat.activity)
        .animation(.easeInOut(duration: 0.25), value: chat.notice)
        .padding(.vertical, 8)
        .padding(.bottom, 12)
        .overlay(alignment: .bottomTrailing) {
            if !detached { resizeHandle }
        }
        .onChange(of: chat.open && chat.detached == detached, initial: true) { _, showing in
            guard showing else { return }
            ClipboardWatcher.shared.refresh()
            focused = true
            ModelUsage.shared.refreshFromDisk()
        }
        .onExitCommand { chat.close() }
    }

    private var resizeHandle: some View {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.ink.opacity(0.5))
                .frame(width: 28, height: 20)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { _ in onResize(.drag(NSEvent.mouseLocation)) }
                    .onEnded { _ in onResize(.endDrag) })
                .help(L("Drag to resize the chat"))
                .accessibilityHidden(true)
    }

    private static let bottomID = "chat-bottom"

    /// The working line, and in Advanced mode the command running now, seen by macOS (active or waiting).
    @ViewBuilder private func workingBlock(since: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            WorkingLine(activity: chat.activity, since: since)
            if uiMode == .advanced, chat.turnUsesTerminal {
                CommandProgressView(monitor: chat.commandMonitor)
                    .onAppear { chat.commandMonitor.watch { [weak chat] in chat?.agentPID } }
                    .onDisappear { chat.commandMonitor.stop() }
            }
        }
    }

    private static func toEnd(_ proxy: ScrollViewProxy) {
        for delay in [0.0, 0.15, 0.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { proxy.scrollTo(bottomID, anchor: .bottom) }
        }
    }

    /// Messages of the open conversation that contain the searched word (accents and case ignored).
    private var findMatches: [UUID] {
        let term = findText.trimmingCharacters(in: .whitespaces)
        guard term.count >= 2 else { return [] }
        return chat.messages.filter { $0.text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil }.map(\.id)
    }

    private func showMatch(_ index: Int) {
        let matches = findMatches
        guard !matches.isEmpty else { return }
        findIndex = (index + matches.count) % matches.count
        NotificationCenter.default.post(name: .notchShowMessage, object: matches[findIndex])
    }

    /// Search in the conversation, as ⌘F in a browser: the count, previous and next (Return, ⇧Return), Esc closes.
    private var findBar: some View {
        let count = findMatches.count
        return HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L("Find in this conversation"), text: $findText)
                .textFieldStyle(.plain).focused($findFocused)
                .onSubmit { showMatch(findIndex + 1) }
                .onChange(of: findText) { _, _ in findIndex = 0; showMatch(0) }
                .onKeyPress(keys: [.return], phases: .down) { press in
                    guard press.modifiers.contains(.shift) else { return .ignored }
                    showMatch(findIndex - 1); return .handled
                }
                .onExitCommand { closeFind() }
            if findText.trimmingCharacters(in: .whitespaces).count >= 2 {
                Text(count == 0 ? L("No match") : "\(min(findIndex + 1, count)) / \(count)")
                    .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
            }
            Button { showMatch(findIndex - 1) } label: { Image(systemName: "chevron.up") }
                .buttonStyle(.notchIcon).disabled(count == 0).help(L("Previous (⇧Return)"))
            Button { showMatch(findIndex + 1) } label: { Image(systemName: "chevron.down") }
                .buttonStyle(.notchIcon).disabled(count == 0).help(L("Next (Return)"))
            Button(action: closeFind) { Image(systemName: "xmark") }
                .buttonStyle(.notchIcon).help(L("Close (Esc)"))
        }
        .font(.system(size: 12.5))
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.ink.opacity(0.06)))
        .padding(.horizontal, 12)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private func closeFind() {
        withAnimation(.easeOut(duration: 0.15)) { finding = false }
        findText = ""
        focused = true
    }

    private func openFind() {
        withAnimation(.easeOut(duration: 0.15)) { finding = true }
        DispatchQueue.main.async { findFocused = true }
    }

    private var messageList: some View {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: (textSize * 1.3).rounded()) {
                        ForEach(chat.messages) { message in
                            let isLast = message.id == chat.messages.last?.id
                            VStack(alignment: .leading, spacing: 4) {
                                if message.role == .user, editingMessage == message.id {
                                    MessageEditor(text: $editText, size: textSize) {
                                        editingMessage = nil
                                    } onSave: {
                                        chat.editMessage(message.id, text: editText)
                                        editingMessage = nil
                                    }
                                } else {
                                Bubble(message: message, typing: chat.state == .waiting && isLast)
                                    .environment(\.artifactsLive, isLast || message.id == chat.messages.last(where: { $0.role == .assistant })?.id)
                                    .environment(\.messageContext, MessageContext(conversation: chat.currentConversationID,
                                                                                   message: message.id, text: message.text))
                                }
                                // Your message: copy, edit or delete it, on hover (as in ChatGPT and Claude).
                                if message.role == .user, editingMessage != message.id, message.quickAction == nil {
                                    HStack(spacing: 2) {
                                        Spacer()
                                        Button { chat.copy(message) } label: { Image(systemName: "doc.on.doc") }
                                            .help(L("Copy"))
                                        Button { editText = message.text; editingMessage = message.id } label: { Image(systemName: "pencil") }
                                            .help(L("Edit: the conversation starts again from this message"))
                                        Button { deletingMessage = message.id } label: { Image(systemName: "trash") }
                                            .help(L("Delete this message and its answer"))
                                    }
                                    .buttonStyle(.notchIcon)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.ink.opacity(0.6))
                                    .disabled(chat.state == .waiting)
                                    .opacity(hoveredMessage == message.id ? 1 : 0)
                                    .animation(.easeOut(duration: 0.12), value: hoveredMessage)
                                }
                                // As in Claude and ChatGPT: while the agent works, a line under its answer says what it is
                                // doing and for how long, so a pause in the text never looks like a finished answer.
                                if isLast, chat.state == .waiting, message.role == .assistant, chat.depth == .quick, !chat.engineRunning {
                                    workingBlock(since: message.date)
                                        .padding(.top, message.text.isEmpty ? 0 : 4)
                                        .transition(.opacity)
                                }
                                if message.role == .assistant, (!message.text.isEmpty || message.images?.isEmpty == false),
                                   !(chat.state == .waiting && isLast) {
                                    MessageFooter(message: message, isLast: isLast, chat: chat)
                                }
                            }
                            .padding(highlighted == message.id ? 6 : 0)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.notchAccent.opacity(highlighted == message.id ? 0.12 : 0)))
                            .onHover { inside in
                                if inside { hoveredMessage = message.id } else if hoveredMessage == message.id { hoveredMessage = nil }
                            }
                            .id(message.id)
                        }
                        // The end of the conversation: in view means the reader is at the latest message.
                        Color.clear.frame(height: 1).id(Self.bottomID)
                            .onAppear { atBottom = true }
                            .onDisappear { atBottom = false }
                    }
                    // Centered reading column, as in the Claude and ChatGPT apps.
                    .frame(maxWidth: ChatTypography.columnWidth(textSize, columnWidth))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity)
                }
                // An existing conversation opens on its latest messages: an explicit scroll once laid out, then again a
                // moment later (long answers and visuals settle their height). `defaultScrollAnchor(.bottom)` with a
                // lazy list left the conversation blank until the reader scrolled.
                .onAppear { Self.toEnd(proxy) }
                .onChange(of: chat.currentConversationID) { _, _ in Self.toEnd(proxy) }
                .onChange(of: chat.messages.count) { _, _ in
                    // A message sent: back to the end, wherever the reader was.
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                }
                .onChange(of: chat.messages.last?.text) { _, _ in
                    // Réponse issue d'un débat : on se place au début (badge, réponse), sinon on suit la fin du texte —
                    // sauf si le lecteur est remonté lire plus haut : on ne l'arrache pas à sa lecture.
                    guard let last = chat.messages.last, atBottom || last.debate != nil else { return }
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(last.id, anchor: last.debate != nil ? .top : .bottom) }
                }
                .onChange(of: chat.state) { _, state in
                    // Answer finished: reveal its footer (model, duration, actions).
                    guard state == .idle, atBottom, let last = chat.messages.last, last.debate == nil else { return }
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                }
                .onReceive(NotificationCenter.default.publisher(for: .notchShowMessage)) { note in
                    // A pin's "Go to the message": the answer comes into view, lit for a moment.
                    guard let id = note.object as? UUID, chat.messages.contains(where: { $0.id == id }) else { return }
                    withAnimation(.easeOut(duration: 0.35)) { proxy.scrollTo(id, anchor: .center); highlighted = id }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                        withAnimation(.easeOut(duration: 0.5)) { if highlighted == id { highlighted = nil } }
                    }
                }
                .overlay(alignment: .bottom) {
                    // Scrolled up: an arrow brings back the latest message, as in the ChatGPT and Claude apps.
                    if !atBottom, !chat.messages.isEmpty {
                        Button {
                            withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                        } label: {
                            Image(systemName: "arrow.down")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.ink.opacity(0.85))
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(.regularMaterial))
                                .overlay(Circle().strokeBorder(.ink.opacity(0.12), lineWidth: 1))
                                .overlay(alignment: .topTrailing) {
                                    // New text arrived below while the reader was up.
                                    if chat.state == .waiting { Circle().fill(Color.notchAccent).frame(width: 8, height: 8) }
                                }
                                .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, 10)
                        .help(L("Go to the latest message"))
                        .accessibilityLabel(L("Go to the latest message"))
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    }
                }
                .animation(.easeOut(duration: 0.2), value: atBottom)
                .confirmationDialog(L("Delete this message and its answer?"),
                                    isPresented: Binding(get: { deletingMessage != nil }, set: { if !$0 { deletingMessage = nil } })) {
                    Button(L("Delete"), role: .destructive) {
                        if let id = deletingMessage { withAnimation(.easeOut(duration: 0.2)) { chat.deleteMessage(id) } }
                        deletingMessage = nil
                    }
                } message: {
                    Text(L("The agent continues from the conversation without them."))
                }
            }
    }

    @ViewBuilder private var statusViews: some View {
            if let activity = chat.activity, chat.depth != .quick || chat.engineRunning || chat.state != .waiting {
                if chat.depth != .quick || chat.engineRunning {
                    HStack(spacing: 6) {
                        AgentPair(active: chat.state == .waiting)
                        ShimmerText(text: activity, size: 12).id(activity)
                    }
                    .animation(.spring(response: 0.45, dampingFraction: 0.85), value: activity)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else {
                    ActivityIndicator(text: activity, kind: activityKind(activity), size: 12.5)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            if let notice = chat.notice {
                Label(notice, systemImage: "info.circle")
                    .font(.system(size: 11)).foregroundStyle(.ink.opacity(0.7)).lineLimit(2)
                    .transition(.opacity)
            }
            if case .failed(let message) = chat.state {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11)).foregroundStyle(Color.notchDanger).lineLimit(2)
            }
            if let approval = chat.approvals.first {
                ApprovalCard(approval: approval, waiting: chat.approvals.count - 1, chat: chat)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
    }

    /// Kind of work shown by the status capsule, from the pending request or the step's wording.
    private func activityKind(_ activity: String) -> ActivityIndicator.Kind {
        if let request = chat.approvals.first {
            _ = request
            return .approval
        }
        if activity == L("Using the browser…") { return .browser }
        if activity == L("Searching the web…") || activity == L("Reading a web page…") { return .web }
        if activity == L("Preparing a command…") || activity == L("Running…") || activity == L("Preparing a file change…") { return .terminal }
        if chat.browserAccess && !chat.terminalAccess && !chat.webAccess { return .browser }
        return chat.webAccess ? .web : .thinking
    }

    /// One line: the model (menu), then the utilities. Everything about the message is in the composer.
    private var header: some View {
        HStack(spacing: 8) {
            if isHome {
                Image(systemName: "bubble.left.and.text.bubble.right.fill").foregroundStyle(Color.notchAccent)
            } else {
                // In a conversation: back to the chats (history, search, new chat), as in the Claude and ChatGPT apps.
                iconButton("chevron.left", L("Back to chats (⌘N)")) { chat.newConversation() }
            }
            routeMenu
            if assistantOn {
                Label(L("Assistant"), systemImage: "waveform")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.notchAccent)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(Color.notchAccent.opacity(0.14)))
                    .help(String(format: L("Assistant mode: %@ · %@ · hold ⌃⌥Space to speak"),
                                 AssistantMode.activeToolsTitle, AssistantMode.autonomy.title))
                    .fixedSize().layoutPriority(-1)
            }
            if !chat.kept {
                ViewThatFits(in: .horizontal) {
                    Label { Text(L("Ephemeral")) } icon: { ChatIcon(name: "notch.ephemeral", size: 11) }
                        .padding(.horizontal, 6).padding(.vertical, 2).fixedSize()
                    ChatIcon(name: "notch.ephemeral", size: 11).padding(5).help(L("Ephemeral"))
                }
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.notchAccent)
                .background(Capsule().fill(Color.notchAccent.opacity(0.18)))
                .layoutPriority(-2)
            }
            Spacer(minLength: 4)
            if !isHome, !chat.messages.isEmpty {
                iconButton("magnifyingglass", L("Find in this conversation (⌘F)")) { finding ? closeFind() : openFind() }
                    .keyboardShortcut("f", modifiers: .command)
                HeaderChip(symbol: "text.bubble", count: chat.side.isEmpty ? nil : chat.side.count / 2, tint: .notchSecondary,
                           busy: chat.sideBusy, help: L("Side chat: ask without adding to the conversation (⌘J)")) {
                    withAnimation(.easeOut(duration: 0.2)) { showSide.toggle() }
                }
                .keyboardShortcut("j", modifiers: .command)
            }
            // The conversation's chips, one style: files, knowledge, pins (each in its feature's color).
            let files = isHome ? [] : ConversationFile.all(in: chat.messages)
            if !files.isEmpty {
                HeaderChip(symbol: "paperclip", count: files.count, tint: ToolTint.attachment,
                           help: String(format: L("Files of this conversation: %d"), files.count)) { showFiles.toggle() }
                    .popover(isPresented: $showFiles, arrowEdge: .bottom) {
                        ConversationFilesPanel(files: files) { showFiles = false }
                    }
            }
            // The glossary works for the agent in both modes; its chip is an Advanced detail.
            if !isHome, uiMode == .advanced, Knowledge.enabled, !chat.knowledge.isEmpty || chat.knowledgeUpdating {
                HeaderChip(symbol: "point.3.connected.trianglepath.dotted",
                           count: chat.knowledge.isEmpty ? nil : chat.knowledge.terms.count,
                           tint: .notchSecondary, busy: chat.knowledgeUpdating,
                           help: chat.knowledgeUpdating
                               ? (chat.knowledge.isEmpty ? L("Building the glossary of this conversation…") : L("Updating the glossary of this conversation…"))
                               : String(format: L("Knowledge of this conversation: %d terms"), chat.knowledge.terms.count)) {
                    if !chat.knowledge.isEmpty { showKnowledge.toggle() }
                }
                .popover(isPresented: $showKnowledge, arrowEdge: .bottom) {
                    KnowledgePanel(chat: chat, title: chat.saved.first { $0.id == chat.currentConversationID }?.title ?? L("Conversation"))
                }
            }
            let pinCount = pins.pins(in: chat.currentConversationID).count
            if !isHome, pinCount > 0 {
                HeaderChip(symbol: "pin.fill", count: pinCount, tint: .notchAccent,
                           help: String(format: L("%d pinned"), pinCount)) { showPins.toggle() }
                    .popover(isPresented: $showPins, arrowEdge: .bottom) {
                        PinsPanel(conversation: chat.currentConversationID) { showPins = false }
                    }
            }
            // The usage fits the room left: full, then compact (bars only), then a single button. The back button
            // and the model picker keep their place (they used to be pushed off the narrow island).
            ViewThatFits(in: .horizontal) {
                usageControls(compact: false)
                usageControls(compact: true)
                iconButton("chart.bar.xaxis", L("Model usage")) { showUsage.toggle() }
                    .popover(isPresented: $showUsage, arrowEdge: .bottom) { ModelUsageView(selected: chat.agent, messages: chat.messages) }
            }
            .layoutPriority(-1)
            resizeMenu
            iconButton(detached ? "pip.enter" : "pip.exit",
                       detached ? L("Attach to the notch") : L("Detach into a window")) { chat.detached.toggle() }
            iconButton("xmark", L("Close (Esc)")) { chat.close() }
        }
    }

    private func usageControls(compact: Bool) -> some View {
        HStack(spacing: 2) {
            Button { showUsage.toggle() } label: { UsageGauge(agent: chat.agent, compact: compact) }
                .buttonStyle(.notch)
                .popover(isPresented: $showUsage, arrowEdge: .bottom) { ModelUsageView(selected: chat.agent, messages: chat.messages) }
            UsageRefreshButton()
        }
        .fixedSize()
    }

    /// Display settings: a panel that stays open while options change (a menu closed after each choice).
    private var resizeMenu: some View {
        // Same round button as the other header actions; the sliders symbol says "settings".
        iconButton("slider.horizontal.3", L("Chat settings: text, appearance, usage, window")) { showSettings.toggle() }
            .popover(isPresented: $showSettings, arrowEdge: .bottom) {
                ChatSettingsView(chat: chat, detached: detached, onResize: onResize)
            }
    }

    /// The model in use, short and readable (icon, model, effort); the picker opens in a panel.
    private var routeMenu: some View {
        Button { showModels.toggle() } label: {
            HStack(spacing: 6) {
                if chat.auto {
                    Image(systemName: "sparkles").foregroundStyle(Color.notchAccent)
                } else if let icon = AppIcons.icon(chat.agent.appBundle) {
                    Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                }
                Text(routeTitle).font(.system(size: 13, weight: .semibold)).foregroundStyle(.ink.opacity(0.88)).lineLimit(1)
                if chat.effort != .automatic {
                    Text(chat.effort.shortTitle).font(.system(size: 10, weight: .semibold)).foregroundStyle(.ink.opacity(0.6))
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(.ink.opacity(0.08)))
                }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.ink.opacity(0.5))
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(Capsule().fill(.ink.opacity(showModels ? 0.10 : 0.0001)))
            .contentShape(Capsule())
            .fixedSize()
        }
        .buttonStyle(.notch)
        .popover(isPresented: $showModels, arrowEdge: .bottom) { ModelPickerView(chat: chat) }
        .disabled(chat.state == .waiting || chat.depth != .quick)
        .help(chat.label)
    }

    /// "Auto", "Opus", "GPT-6.2-Sol": the model alone (the agent is in the icon).
    private var routeTitle: String {
        if chat.auto { return L("Auto") }
        let id = chat.model
        if chat.agent == .claudeCode { return id.isEmpty ? "Claude" : TaskRouter.modelTitle(id) }
        return id.isEmpty ? (CodexConfig.defaultModel ?? "Codex") : (chat.agent.models.first { $0.id == id }?.title ?? id)
    }

    /// Profondeur : Rapide, Vérifié, Débat (⌘1, ⌘2, ⌘3), comme un sélecteur segmenté iOS.
    /// Answer depth, compact: Quick, Verified (reviewed by the other agent) or Debate. ⌘1 ⌘2 ⌘3.
    private var depthMenu: some View {
        Menu {
            ForEach(Array(AnswerDepth.allCases.enumerated()), id: \.element) { index, d in
                Button { chat.selectDepth(d) } label: {
                    Label("\(d.title)  ⌘\(index + 1)", systemImage: chat.depth == d ? "checkmark" : "")
                }
                .disabled(d != .quick && chat.multiAgentUnavailable != nil)
            }
        } label: {
            Text(chat.depth.title)
                .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(chat.depth == .quick ? .ink.opacity(0.7) : Color.notchAccent)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(chat.state == .waiting)
        .help(chat.depth.detail)
    }

    /// Composer tool: icon only, tinted background when on.
    /// Composer tool: icon only; when on, in the accent of Notch (the same for every option).
    private func tool(_ symbol: String, _ help: String, on: Bool = false, tint: Color = .notchAccent,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ChatIcon(name: symbol, size: 15)
                .foregroundStyle(on ? tint : .ink.opacity(0.6))
                .frame(width: 34, height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(on ? tint.opacity(0.18) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.notchIcon)
        .help(help)
        .accessibilityLabel(help)
    }

    /// Simple mode: one "+" for everything (attach, capture, options), the microphone, and what is on shown as
    /// small removable pills, as in the ChatGPT and Claude apps.
    private var simpleTools: some View {
        HStack(spacing: 6) {
            Menu {
                Group {
                Button { chooseDocument() } label: { Label(L("Add a file or an image"), systemImage: "paperclip") }
                Button { NotificationCenter.default.post(name: .notchCaptureScreen, object: nil) } label: {
                    Label(L("Take a screenshot (⌃⌥S)"), systemImage: "camera.viewfinder")
                }
                Button { attach.toggle() } label: { Label(attach ? L("Do not attach the clipboard") : L("Attach the clipboard"), systemImage: "doc.on.clipboard") }
                Button { createImage.toggle() } label: { Label(L("Create an image"), systemImage: "photo.badge.plus") }
                Divider()
                Toggle(isOn: Binding(get: { chat.webAccess }, set: { _ in chat.toggleWeb() })) { Label(L("Search the web"), systemImage: "globe") }
                Toggle(isOn: Binding(get: { chat.terminalAccess }, set: { _ in chat.toggleTerminal() })) { Label(L("Use the terminal"), systemImage: "terminal") }
                Toggle(isOn: Binding(get: { chat.browserAccess }, set: { _ in chat.toggleBrowser() })) { Label(L("Use my browser"), systemImage: "macwindow.and.cursorarrow") }
                Toggle(isOn: Binding(get: { !chat.kept }, set: { _ in chat.toggleEphemeral() })) { Label(L("Ephemeral chat"), systemImage: "eye.slash") }
                Toggle(isOn: $assistantOn) { Label(L("Assistant mode"), systemImage: "waveform") }
                }
                // macOS hides menu icons unless asked: titles and icons, as in the Claude and ChatGPT apps.
                .labelStyle(.titleAndIcon)
            } label: {
                Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).foregroundStyle(.ink.opacity(0.7))
                    .frame(width: 30, height: 30).background(Circle().fill(.ink.opacity(0.08)))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help(L("Add files, a screenshot, or turn options on"))
            .disabled(chat.state == .waiting)
            tool("mic", L("Dictate (macOS dictation)")) {
                focused = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    NSApp.sendAction(Selector(("startDictation:")), to: nil, from: nil)
                }
            }
            .disabled(chat.state == .waiting)
            // What is on, as pills: one click turns it off.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    if chat.webAccess { pill(L("Web"), "globe", tint: ToolTint.web) { chat.toggleWeb() } }
                    if chat.terminalAccess { pill(L("Terminal"), "terminal", tint: ToolTint.terminal) { chat.toggleTerminal() } }
                    if chat.browserAccess { pill(L("Browser"), "macwindow.and.cursorarrow", tint: ToolTint.browser) { chat.toggleBrowser() } }
                    if !chat.kept { pill(L("Ephemeral"), "eye.slash", tint: ToolTint.ephemeral) { chat.toggleEphemeral() } }
                    if attach { pill(L("Clipboard"), "doc.on.clipboard", tint: ToolTint.clipboard) { attach = false } }
                    if createImage { pill(L("Image"), "photo", tint: ToolTint.image) { createImage = false } }
                }
            }
            Spacer(minLength: 6)
            depthMenu
        }
    }

    private func pill(_ title: String, _ symbol: String, tint: Color = .notchAccent, off: @escaping () -> Void) -> some View {
        Button(action: off) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                Text(title)
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).opacity(0.6)
            }
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(tint.opacity(0.14)))
        }
        .buttonStyle(.notch)
        .help(String(format: L("Turn off: %@"), title))
    }

    /// Messages waiting for the answer in progress: each can be removed, or sent now to steer the answer.
    @ViewBuilder private var queuedStrip: some View {
        if !chat.queued.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(chat.queued.enumerated()), id: \.element.id) { index, item in
                    HStack(spacing: 8) {
                        Image(systemName: "clock.arrow.circlepath").foregroundStyle(Color.notchAccent)
                        Text(item.text).font(.system(size: 12)).foregroundStyle(.ink.opacity(0.85)).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 6)
                        Text(index == 0 ? L("Next") : String(format: L("#%d"), index + 1))
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(.ink.opacity(0.45))
                        if chat.state == .waiting {
                            Button { let text = item.text; chat.removeQueued(item.id); chat.steer(text) } label: {
                                Label(L("Steer now"), systemImage: "arrow.turn.up.right").font(.system(size: 11, weight: .semibold))
                            }
                            .buttonStyle(.notch).foregroundStyle(Color.notchAccent)
                            .help(L("Stop the answer in progress and continue with this message (⌘Return)"))
                        }
                        Button { chat.removeQueued(item.id) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                            .buttonStyle(.notchIcon).foregroundStyle(.ink.opacity(0.5)).help(L("Remove from the queue"))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.notchAccent.opacity(0.08)))
                }
            }
            .padding(.horizontal, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// Composer as in current chat apps: the field, then one quiet row of tools, in a single card.
    private var inputBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let reason = chat.multiAgentUnavailable {
                Label(reason, systemImage: "pause.circle")
                    .font(.system(size: 11)).foregroundStyle(Color.notchWarning)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(reason)
            }
            if let fileError {
                Label(fileError, systemImage: "exclamationmark.triangle").font(.system(size: 11))
                    .foregroundStyle(Color.notchWarning)
            }
            VStack(alignment: .leading, spacing: 8) {
                if document != nil || !pendingImages.isEmpty { attachmentStrip }
                HStack(alignment: .bottom, spacing: 8) {
                    TextField(isHome ? L("Ask, search your chats or type /…")
                              : chat.state == .waiting ? L("Next message: Return queues it, ⌘Return steers the answer") : L("Ask… or type /"),
                              text: $draft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: textSize))
                        .lineSpacing(ChatTypography.lineSpacing(textSize) / 2)
                        .foregroundStyle(.ink)
                        .lineLimit(1...10)
                        .focused($focused)
                        .onSubmit(send)
                        .onKeyPress(keys: [.return], phases: .down) { press in
                            // ⇧Return (or ⌥Return): a new line where the cursor is, as in the Claude and ChatGPT apps.
                            if press.modifiers.contains(.option) || press.modifiers.contains(.shift) {
                                NSApp.sendAction(#selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), to: nil, from: nil)
                                return .handled
                            }
                            // While an answer runs: Return queues the message, ⌘Return steers the answer with it.
                            if chat.state == .waiting, !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                if press.modifiers.contains(.command) { chat.steer(draft) } else { chat.enqueue(draft) }
                                draft = ""
                                return .handled
                            }
                            if let selection, paletteItems.indices.contains(selection) { activate(paletteItems[selection]) }
                            else { send() }
                            return .handled
                        }
                        .onKeyPress(phases: .down) { press in
                            // ⌘B, ⌘I, ⌘E, ⌘K, ⇧⌘X, ⇧⌘C, ⇧⌘L: Markdown formatting of the selection.
                            guard press.modifiers.contains(.command), !press.modifiers.contains(.option),
                                  let c = press.characters.lowercased().first,
                                  let style = MarkdownInput.Style.matching(c, shift: press.modifiers.contains(.shift))
                            else { return .ignored }
                            return MarkdownInput.apply(style) ? .handled : .ignored
                        }
                        .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
                            let items = paletteItems
                            guard !items.isEmpty, !draft.contains("\n") else { return .ignored }
                            let down = press.key == .downArrow
                            switch selection {
                            case nil: selection = down ? 0 : nil
                            case let i?: selection = down ? min(i + 1, items.count - 1) : (i == 0 ? nil : i - 1)
                            }
                            return .handled
                        }
                        .onKeyPress(keys: [.tab], phases: .down) { _ in
                            // Tab completes the "/" command so that text can follow.
                            let commands = slashCommands
                            guard !commands.isEmpty else { return .ignored }
                            draft = commands[min(selection ?? 0, commands.count - 1)].name + " "
                            return .handled
                        }
                        .padding(.vertical, 3)
                    // Formatting: the shortcuts work in both modes; the Aa menu is an Advanced control.
                    if uiMode == .advanced {
                    Menu {
                        ForEach(MarkdownInput.Style.allCases) { style in
                            Button { focused = true; MarkdownInput.apply(style) } label: {
                                Label(style.shortcut.map { "\(style.title)  \($0)" } ?? style.title, systemImage: style.symbol)
                            }
                        }
                    } label: {
                        Image(systemName: "textformat").font(.system(size: 13, weight: .medium)).foregroundStyle(.ink.opacity(0.5))
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .padding(.bottom, 7)
                    .help(L("Format the text (Markdown)"))
                    .accessibilityLabel(L("Format"))
                    }
                    // Send, or stop while an answer is being written (as in current chat apps).
                    Button { chat.state == .waiting ? chat.stop() : send() } label: {
                        Image(systemName: chat.state == .waiting ? "stop.circle.fill" : "arrow.up.circle.fill")
                            .font(.system(size: 28))
                            .contentTransition(.symbolEffect(.replace))
                            .foregroundStyle(chat.state == .waiting ? .ink.opacity(0.85)
                                             : draft.isEmpty ? .ink.opacity(0.3) : Color.notchAccent)
                            .background { if chat.state == .waiting { WorkingRing().frame(width: 36, height: 36) } }
                    }
                    .buttonStyle(.notch)
                    .disabled((draft.isEmpty && document == nil && pendingImages.isEmpty && chat.state != .waiting) || fileLoading)
                    .help(chat.state == .waiting ? L("Stop") : L("Send"))
                    .accessibilityLabel(chat.state == .waiting ? L("Stop") : L("Send"))
                }
                if uiMode == .simple { simpleTools } else {
                HStack(spacing: 2) {
                    tool("doc.on.clipboard", attach ? L("The clipboard will be attached") : L("Attach the clipboard"), on: attach, tint: ToolTint.clipboard) {
                        attach.toggle()
                    }
                    tool("mic", L("Dictate (macOS dictation)")) {
                        focused = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            NSApp.sendAction(Selector(("startDictation:")), to: nil, from: nil)
                        }
                    }
                    .disabled(chat.state == .waiting)
                    tool("camera.viewfinder", L("Screenshot: select an area or a window to add it (⌃⌥S)")) {
                        NotificationCenter.default.post(name: .notchCaptureScreen, object: nil)
                    }
                    .disabled(chat.state == .waiting || pendingImages.count >= 4)
                    tool("paperclip", L("Attach images or a file (or drop them on the notch)"),
                         on: document != nil || !pendingImages.isEmpty, tint: ToolTint.attachment) { chooseDocument() }
                        .disabled(fileLoading || chat.state == .waiting)
                    tool("photo.badge.plus", createImage ? L("Image creation on · Codex") : L("Create an image with Codex"), on: createImage, tint: ToolTint.image) {
                        createImage.toggle()
                    }
                    .disabled(chat.state == .waiting)
                    Divider().frame(height: 14).padding(.horizontal, 4)
                    tool(chat.webAccess ? "globe.americas.fill" : "globe",
                         chat.webAccess ? L("Web on: the agent can search and read pages") : L("Give web access (slower answers)"),
                         on: chat.webAccess, tint: ToolTint.web) { chat.toggleWeb() }
                    tool("terminal", chat.terminalAccess ? L("Terminal on: the agent can run commands on this Mac, each one approved by you")
                                                         : L("Let the agent run commands on this Mac (you approve each one)"),
                         on: chat.terminalAccess, tint: ToolTint.terminal) { chat.toggleTerminal() }
                    tool("macwindow.and.cursorarrow", chat.browserAccess ? L("Browser on: the agent reads pages freely and asks you before clicking, typing or sending anything")
                                                                         : L("Let the agent use your web browser (you approve every click and entry)"),
                         on: chat.browserAccess, tint: ToolTint.browser) { chat.toggleBrowser() }
                    tool("notch.ephemeral", chat.kept ? L("Saved in history · click to make this conversation ephemeral")
                                                : L("Ephemeral: not saved, erased when closed · click to save it"),
                         on: !chat.kept, tint: ToolTint.ephemeral) { chat.toggleEphemeral() }
                    Spacer(minLength: 6)
                    quickActionMenu
                    depthMenu
                }
                }
            }
            .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 6)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.ink.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.ink.opacity(0.1), lineWidth: 1))
        }
    }

    private func chooseDocument() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = true
        picker.message = L("Choose images, a text file, CSV, code or a PDF with selectable text.")
        picker.begin { response in
            guard response == .OK, chat.open else { return }
            picker.urls.forEach(take)
        }
    }

    /// A file for the next message: images are kept as images (four at most), anything else is read as text or PDF.
    private func take(_ url: URL) {
        fileError = nil
        if ChatImage.isImage(url) {
            guard pendingImages.count < 4 else { fileError = L("Four images at most per message."); return }
            if !pendingImages.contains(url) { pendingImages.append(url) }
            focused = true
            return
        }
        fileLoading = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try ChatDocument.read(url) } }.value
            fileLoading = false
            guard chat.open else { return }
            switch result {
            case .success(let selected):
                document = selected
            case .failure(let error):
                switch error {
                case ChatDocument.ReadError.tooLarge: fileError = L("The file is too large to attach.")
                case ChatDocument.ReadError.noText: fileError = L("The file contains no extractable text.")
                default: fileError = L("This file could not be read as text, PDF or image.")
                }
            }
            focused = true
        }
    }

    /// Drop on the chat: Finder files, or image data (from a browser or a screenshot preview), saved to a temporary file.
    private func drop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async { chat.droppedFiles.append(url) }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                accepted = true
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data else { return }
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("Dropped image \(UUID().uuidString.prefix(6))")
                    guard (try? data.write(to: url)) != nil else { return }
                    DispatchQueue.main.async { chat.droppedFiles.append(url) }
                }
            }
        }
        return accepted
    }

    private var attachmentStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(pendingImages, id: \.self) { url in
                    ZStack(alignment: .topTrailing) {
                        AttachmentThumbnail(url: url)
                        Button { pendingImages.removeAll { $0 == url } } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 13))
                                .foregroundStyle(.white, .black.opacity(0.6))
                        }
                        .buttonStyle(.notch).offset(x: 4, y: -4)
                        .accessibilityLabel(L("Remove image"))
                    }
                }
                if let document {
                    HStack(spacing: 5) {
                        Label(document.name, systemImage: "doc.text").lineLimit(1)
                        Button { self.document = nil } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.notch).accessibilityLabel(L("Remove file"))
                    }
                    .font(.system(size: 11)).foregroundStyle(.ink.opacity(0.8))
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.ink.opacity(0.08)))
                }
            }
            .padding(.top, 4).padding(.trailing, 4)
        }
    }

    private var quickActionMenu: some View {
        Menu {
            if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Menu(L("Draft")) { quickActions { draft } }
            }
            if let answer = chat.lastAnswerText {
                Menu(L("Last answer")) { quickActions { answer } }
            }
            Menu(L("Clipboard")) { quickActions { NSPasteboard.general.string(forType: .string) ?? "" } }
        } label: {
            Image(systemName: "bolt")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.ink.opacity(0.55))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(chat.state == .waiting)
        .help(L("Apply a quick action in this conversation"))
    }

    private func quickActions(text: @escaping () -> String) -> some View {
        ForEach(AIAction.allCases) { action in
            Button {
                chat.apply(action, to: text())
                focused = true
            } label: {
                Label(action.title, systemImage: action.symbol)
            }
        }
    }

    private func labelButton(_ symbol: String, _ title: String, help: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.system(size: 11, weight: .semibold))
                .lineLimit(1).fixedSize()
                .foregroundStyle(tint ?? .ink.opacity(0.75))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Capsule().fill(.ink.opacity(0.08)))
        }
        .buttonStyle(.notch)
        .help(help)
        .accessibilityLabel(help)
    }

    /// Return on a palette row: ask, reopen a conversation, or run a command.
    private func activate(_ item: PaletteItem) {
        switch item {
        case .ask: send()
        case .conversation(let c, _):
            draft = ""
            chat.resume(c)
        case .command(let command): run(command, rest: "")
        }
        selection = nil
        focused = true
    }

    /// Runs a "/" command. Text after it is sent (toggles, depth) or transformed (quick actions; clipboard when empty).
    private func run(_ command: SlashCommand, rest: String) {
        draft = ""
        selection = nil
        focused = true
        if let action = command.action {
            return chat.apply(action, to: rest.isEmpty ? NSPasteboard.general.string(forType: .string) ?? "" : rest)
        }
        switch command {
        case .new: chat.newConversation()
        case .web: if rest.isEmpty || !chat.webAccess { chat.toggleWeb() }
        case .terminal: if rest.isEmpty || !chat.terminalAccess { chat.toggleTerminal() }
        case .browser: if rest.isEmpty || !chat.browserAccess { chat.toggleBrowser() }
        case .quick: chat.selectDepth(.quick)
        case .verified: chat.selectDepth(.verified)
        case .debate: chat.selectDepth(.debate)
        case .ephemeral: chat.toggleEphemeral()
        case .image: createImage = true
        default: break
        }
        if !rest.isEmpty {
            chat.send(rest, attachClipboard: attach, document: document, image: createImage)
            attach = false; document = nil; createImage = false
        }
    }

    private func send() {
        if let parsed = SlashCommand.parse(draft.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return run(parsed.command, rest: parsed.rest)
        }
        let text = draft
        let empty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard chat.state != .waiting, !fileLoading, document != nil || !pendingImages.isEmpty || !empty else { return }
        draft = ""
        let fallback = !pendingImages.isEmpty && document == nil
            ? (pendingImages.count > 1 ? L("Analyze these images.") : L("Analyze this image.")) : L("Analyze this file.")
        chat.send(empty ? fallback : text, attachClipboard: attach, document: document, image: createImage, attachments: pendingImages)
        attach = false
        createImage = false
        document = nil
        pendingImages = []
        fileError = nil
    }

    private func iconButton(_ symbol: String, _ help: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint ?? .ink.opacity(0.7))
                .frame(width: 30, height: 30)
                .background(Circle().fill(.ink.opacity(0.08)))
        }
        .buttonStyle(.notch)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Message, as in current chat apps: your messages in a tinted bubble on the right; answers full width,
/// without a bubble, rendered as Markdown (headings, lists, tables, code), with animated dots while waiting.
/// Command the agent wants to run: shown in full, it runs only after "Allow".
struct ApprovalCard: View {
    let approval: ToolApproval
    /// Other requests queued behind this one.
    let waiting: Int
    @ObservedObject var chat: ChatSession

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "terminal.fill").foregroundStyle(Color.notchWarning)
                Text(String(format: L("%@ wants to run · %@"), approval.agent.title, approval.tool))
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.ink.opacity(0.9))
                Spacer(minLength: 4)
                if waiting > 0 {
                    Text(String(format: L("+%d waiting"), waiting))
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(.ink.opacity(0.6))
                }
            }
            ScrollView {
                Text(approval.tool == "Bash" || approval.tool.hasPrefix("exec") || approval.tool == "shell"
                     ? CodeHighlighting.render(approval.detail, language: "bash") : AttributedString(approval.detail))
                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(.ink.opacity(0.9))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 110)
            .fixedSize(horizontal: false, vertical: true)
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8).fill(.inset))
            HStack(spacing: 8) {
                Button(L("Deny")) { chat.decide(approval.id, allow: false) }
                Spacer(minLength: 4)
                if let rule = approval.rule {
                    Button(L("Always allow")) {
                        ApprovalRules.shared.add(rule)
                        chat.decide(approval.id, allow: true)
                    }
                    .help(String(format: L("Allow « %@ » from now on, in the chat and in your terminals (Settings › Approvals to remove it)"),
                                 rule.replacingOccurrences(of: "Bash: ", with: "")))
                }
                Button(L("Allow for this chat")) { chat.decide(approval.id, allow: true, always: true) }
                    .help(L("Run this command and the next ones of this conversation without asking"))
                Button(L("Allow")) { chat.decide(approval.id, allow: true) }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.notchWarning)
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(.ink.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.notchWarning.opacity(0.5), lineWidth: 1))
        .padding(.horizontal, 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(format: L("%@ wants to run · %@"), approval.agent.title, approval.tool))
    }
}

/// Small preview of an image to analyze, decoded at thumbnail size only.
struct AttachmentThumbnail: View {
    let url: URL
    var size: CGFloat = 44
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().scaledToFill() }
            else { Image(systemName: "photo").foregroundStyle(.ink.opacity(0.5)) }
        }
        .frame(width: size, height: size)
        .background(.ink.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .help(url.lastPathComponent)
        .task(id: url) {
            image = await Task.detached(priority: .utility) { () -> NSImage? in
                guard let cg = ChatImage.thumbnail(url, maxPixel: 192) else { return nil }
                return NSImage(cgImage: cg, size: .zero)
            }.value
        }
    }
}

struct Bubble: View {
    /// The user's message with its Markdown styles (bold, italic, code, links); plain text when it does not parse.
    static func userText(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }

    let message: ChatMessage
    let typing: Bool
    @Environment(\.chatTextSize) private var size
    @AppStorage(ChatTypography.bubbleKey) private var bubbleStyle = ChatBubbleStyle.neutral

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 60)
                VStack(alignment: .leading, spacing: 4) {
                    if let action = message.quickAction {
                        Label(action.title, systemImage: action.symbol).font(.system(size: 11, weight: .semibold))
                    }
                    if let document = message.document {
                        Label(document.name, systemImage: "paperclip").font(.system(size: 11, weight: .semibold))
                    }
                    if let images = message.images, !images.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(images) { image in
                                Button { ArtifactViewer.show(image: image.url) } label: {
                                    AttachmentThumbnail(url: image.url, size: 64)
                                }
                                .buttonStyle(.plain)
                                .help(String(format: L("Open %@"), image.url.lastPathComponent))
                                .accessibilityLabel(String(format: L("Open %@"), image.url.lastPathComponent))
                            }
                        }
                    }
                    Text(Self.userText(message.text + (message.clipboard != nil ? "\n📋 " + L("clipboard attached") : "")))
                        .font(.system(size: size))
                        .lineSpacing(ChatTypography.lineSpacing(size))
                        .lineLimit(message.quickAction == nil ? nil : 3)
                        .textSelection(.enabled)
                }
                    .foregroundStyle(bubbleStyle == .accent ? Color.white : Color.ink)
                    .padding(.horizontal, (size * 0.95).rounded()).padding(.vertical, (size * 0.6).rounded())
                    .background(RoundedRectangle(cornerRadius: size * 1.25, style: .continuous).fill(bubbleStyle.fill))
            }
        } else if message.text.isEmpty && typing && (message.thinking ?? "").isEmpty {
            // Waiting for the first words: the notice of a switch or of a queued message stays visible above the dots.
            VStack(alignment: .leading, spacing: 7) {
                if let notice = message.switchNotice { SwitchNotice(text: notice) }
                if let view = message.browserView { BrowserViewCard(view: view, live: true) }
            }
        } else {
            VStack(alignment: .leading, spacing: 7) {
                if let notice = message.switchNotice { SwitchNotice(text: notice) }
                if message.debate == nil, let live = message.debateLive, !live.isEmpty {
                    DebateExchangeView(steps: live, active: typing, seconds: nil)
                }
                if let thinking = message.thinking, !thinking.isEmpty {
                    ThinkingView(text: thinking, seconds: message.thinkingSeconds, active: typing && message.text.isEmpty)
                }
                if let tools = message.tools, !tools.isEmpty { ToolsUsedView(tools: tools) }
                if let view = message.browserView { BrowserViewCard(view: view, live: typing) }
                if let debate = message.debate { DebateBadge(result: debate) }
                MarkdownView(text: message.text, highlightCode: !typing)
                // The agent is writing a visual file: the same animated card as for a block being written.
                if typing, let kind = ArtifactFiles.beingWritten(message.tools), !ArtifactFiles.hasInline(message.text) {
                    ArtifactGenerating(kind: kind, lines: 0)
                }
                // One card per visual: when the answer already shows it as a block, the copy saved as a file is not repeated.
                let inline = !typing && ArtifactFiles.hasInline(message.text)
                if !typing && !inline {
                    // Files the agent wrote (.svg, .html) and named in its answer: previewed here.
                    ForEach(ArtifactFiles.find(in: message.text), id: \.self) { url in
                        if let code = try? String(contentsOf: url, encoding: .utf8) {
                            ArtifactCard(kind: url.pathExtension.lowercased() == "svg" ? .svg : .html, code: code, file: url)
                        }
                    }
                }
                ForEach(message.images ?? []) { image in
                    // A generated SVG is a live artifact (hover, tooltips), not a flattened picture.
                    if image.url.pathExtension.lowercased() == "svg", inline {
                        EmptyView()
                    } else if image.url.pathExtension.lowercased() == "svg", let code = try? String(contentsOf: image.url, encoding: .utf8) {
                        ArtifactCard(kind: .svg, code: code, file: image.url)
                    } else {
                        ChatImagePreview(artifact: image)
                    }
                }
                if let debate = message.debate { DebateDetails(result: debate) }
            }
            .font(.system(size: size))
            .foregroundStyle(.ink.opacity(0.95))
            .textSelection(.enabled)
        }
    }
}

/// Above an answer given by the other agent after a usage limit: what happened, in one glance.
struct SwitchNotice: View {
    let text: String
    @Environment(\.chatTextSize) private var size

    var body: some View {
        Label(text, systemImage: "arrow.triangle.2.circlepath")
            .font(.system(size: max(11, size - 3), weight: .medium))
            .foregroundStyle(Color.notchWarning)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(Color.notchWarning.opacity(0.14)))
            .overlay(Capsule().strokeBorder(Color.notchWarning.opacity(0.35), lineWidth: 1))
            .fixedSize(horizontal: false, vertical: true)
            .help(L("Model switched"))
            .accessibilityLabel(text)
    }
}

/// Under each answer: the model(s) that produced it, the duration, and actions (copy, regenerate, second opinion).
struct MessageFooter: View {
    let message: ChatMessage
    let isLast: Bool
    @ObservedObject var chat: ChatSession
    @ObservedObject private var speech = Speech.shared
    @State private var copied = false

    var body: some View {
        HStack(spacing: 10) {
            ModelChip(names: message.debate?.models ?? message.model.map { [$0] } ?? [],
                      seconds: message.debate?.seconds ?? message.seconds)
            if let tokens = message.tokens, tokens.total > 0 {
                if UIMode.current == .advanced { TokenChip(tokens: tokens, alert: message.tokenAlert) }
                else if let alert = message.tokenAlert {
                    Label(L("Used a lot"), systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(Color.notchWarning).help(alert)
                }
            }
            Spacer(minLength: 4)
            action(speech.speakingID == message.id ? "stop.circle" : "speaker.wave.2",
                   speech.speakingID == message.id ? L("Stop reading") : L("Read aloud")) {
                Speech.shared.toggle(message.id, text: message.text)
            }
            action(copied ? "checkmark" : "doc.on.doc", L("Copy")) {
                chat.copy(message)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
            }
            if isLast {
                action("arrow.clockwise", L("Regenerate")) { chat.regenerate() }
                if message.debate == nil {
                    let reason = chat.multiAgentUnavailable
                    action("person.2.badge.gearshape", reason.map { L("Second opinion") + " · " + $0 } ?? L("Second opinion")) {
                        chat.secondOpinion()
                    }
                    .disabled(reason != nil || chat.state == .waiting)
                    .opacity(reason == nil ? 1 : 0.5)
                }
            }
        }
        .padding(.bottom, 4)
    }

    private func action(_ symbol: String, _ help: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(.ink.opacity(0.6))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 30, height: 30)
        }
        .buttonStyle(.notchIcon)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Models used for an answer, with the agent's native icon (Claude, Codex).
struct ModelChip: View {
    let names: [String]
    let seconds: Double?

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                if index > 0 { Text("+").foregroundStyle(.ink.opacity(0.35)) }
                if let icon = AppIcons.icon(name.hasPrefix("Claude") ? "com.anthropic.claudefordesktop" : "com.openai.codex") {
                    Image(nsImage: icon).resizable().frame(width: 12, height: 12)
                }
                Text(name).lineLimit(1)
            }
            if let seconds { Text(String(format: "· %.1f s", seconds)).foregroundStyle(.ink.opacity(0.4)) }
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(.ink.opacity(0.55))
    }
}

/// Empty conversation: what Notch can do, and how.
struct EmptyChat: View {
    var body: some View {
        VStack(spacing: 8) {
            AgentPair(active: false).scaleEffect(1.4).padding(.bottom, 4)
            Text(L("Ask anything")).font(.system(size: 15, weight: .semibold)).foregroundStyle(.ink.opacity(0.9))
            Text(L("Claude Code and Codex, through the CLIs on this Mac. Quick, Verified or Debate. Markdown, web, English or French."))
                .font(.system(size: 11)).foregroundStyle(.ink.opacity(0.5)).multilineTextAlignment(.center)
            Text(L("↑↓ choose · / commands · ⌘N new · ⌘1 ⌘2 ⌘3 depth · Esc close"))
                .font(.system(size: 10)).foregroundStyle(.ink.opacity(0.35))
        }
        .frame(maxWidth: .infinity).padding(.top, 24).padding(.horizontal, 20)
    }
}

/// Raccourci clavier global (⌃⌥Espace par défaut), sans autorisation d'accessibilité (API Carbon des raccourcis).
final class GlobalHotKey {
    private var ref: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let identifier: UInt32
    private let action: () -> Void
    /// Called when the shortcut is released (push-to-talk).
    var onRelease: (() -> Void)?

    init(keyCode: UInt32 = UInt32(kVK_Space), modifiers: UInt32 = UInt32(controlKey | optionKey), action: @escaping () -> Void) {
        self.action = action
        identifier = keyCode
        var specs = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
            var pressed = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                    MemoryLayout<EventHotKeyID>.size, nil, &pressed) == noErr,
                  pressed.signature == 0x4E544348, pressed.id == hotKey.identifier else { return OSStatus(eventNotHandledErr) }
            let released = GetEventKind(event) == UInt32(kEventHotKeyReleased)
            DispatchQueue.main.async { if released { hotKey.onRelease?() } else { hotKey.action() } }
            return noErr
        }, 2, &specs, context, &handlerRef)
        let id = EventHotKeyID(signature: OSType(0x4E544348), id: identifier)   // « NTCH »
        RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref)
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}

/// Panneau qui peut recevoir le clavier sans activer l'application (comme Spotlight).
/// The chat's keys, shared by the notch's panel and the detached chat window.
@MainActor
enum ChatKeys {
    /// A click on an inactive panel or chat window makes it key first, so the click reaches its target:
    /// menus (model, depth, Organize, Aa) used to open late, or not at all, from an inactive window.
    static func prepare(_ window: NSWindow, for event: NSEvent) {
        if event.type == .leftMouseDown || event.type == .rightMouseDown, !window.isKeyWindow {
            if window.styleMask.contains(.titled) { NSApp.activate(ignoringOtherApps: true) }
            window.makeKey()
        }
    }

    /// Editing shortcuts in a window without an Edit menu of its own; true when handled.
    static func perform(_ event: NSEvent, in window: NSWindow, editing: Bool, pasteImage: (() -> Bool)?) -> Bool {
        guard editing, let responder = window.firstResponder else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        guard let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
        if modifiers == [.command, .shift], key == "z", let undo = responder.undoManager, undo.canRedo { undo.redo(); return true }
        if modifiers == .command, key == "v", pasteImage?() == true { return true }
        if modifiers == .command {
            let actions = ["a": "selectAll:", "c": "copy:", "v": "paste:", "x": "cut:"]
            if let action = actions[key], responder.tryToPerform(NSSelectorFromString(action), with: window) { return true }
            if key == "z", let undo = responder.undoManager, undo.canUndo { undo.undo(); return true }
        }
        return false
    }
}

/// The detached chat: a real window (not a panel), so macOS gives it everything a window has — close, minimize to
/// the Dock, zoom, full screen, tiling — and keeps its title bar reachable whatever its size.
final class ChatAppWindow: NSWindow {
    var handleKey: ((NSEvent) -> Bool)?
    var pasteImage: (() -> Bool)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown && handleKey?(event) == true { return }
        ChatKeys.prepare(self, for: event)
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handleKey?(event) == true { return true }
        if ChatKeys.perform(event, in: self, editing: true, pasteImage: pasteImage) { return true }
        return super.performKeyEquivalent(with: event)
    }
}

final class KeyablePanel: NSPanel {
    var handleKey: ((NSEvent) -> Bool)?
    var chatEditingKeys: (() -> Bool)?
    /// ⌘V with an image in the clipboard: attached to the message (true when handled).
    var pasteImage: (() -> Bool)?
    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown && handleKey?(event) == true { return }
        ChatKeys.prepare(self, for: event)
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handleKey?(event) == true { return true }
        if ChatKeys.perform(event, in: self, editing: chatEditingKeys?() == true, pasteImage: pasteImage) { return true }
        return super.performKeyEquivalent(with: event)
    }
}

/// Les deux agents côte à côte, animés pendant qu'ils travaillent.
struct AgentPair: View {
    let active: Bool
    var body: some View {
        HStack(spacing: -4) {
            ForEach(["com.anthropic.claudefordesktop", "com.openai.codex"], id: \.self) { bundle in
                if let icon = AppIcons.icon(bundle) {
                    Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                        .phaseAnimator([false, true], trigger: active) { view, up in
                            view.offset(y: active && !Motion.reduced && up ? -2 : 0)
                        } animation: { _ in .easeInOut(duration: 0.5) }
                }
            }
        }
    }
}

/// Badge du résultat : accord (vert) ou désaccord (orange), durée et nombre d'appels.
struct DebateBadge: View {
    let result: DebateResult
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: result.agreement ? "checkmark.seal.fill" : "exclamationmark.bubble.fill")
            Text(result.agreement ? L("Agreement") : L("Disagreement"))
            Text("· " + String(format: L("%.0f s · %d calls"), result.seconds, result.calls))
                .foregroundStyle(.ink.opacity(0.55))
        }
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundStyle(result.agreement ? Color.notchSuccess : Color.notchWarning)
    }
}

/// Désaccords restants (toujours visibles) et « Voir le débat » (étapes dépliables).
struct DebateDetails: View {
    let result: DebateResult
    @State private var expanded = false
    @Environment(\.chatTextSize) private var size
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let d = result.disagreements, !d.isEmpty, !result.agreement {
                Label(String(d.prefix(400)), systemImage: "arrow.triangle.branch")
                    .font(.system(size: 11)).foregroundStyle(Color.notchWarning.opacity(0.9))
            }
            DebateExchangeView(steps: result.steps, active: false, seconds: result.seconds)
        }
    }
}

/// The exchange between the two models, folded like the reasoning: "Debating…" while it runs, then
/// "Debate · 4 exchanges · 32 s". Unfolded, each contribution with its model, written live.
struct DebateExchangeView: View {
    let steps: [DebateStep]
    let active: Bool
    let seconds: Double?
    @State private var open = false
    @Environment(\.chatTextSize) private var size

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { open.toggle() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .symbolEffect(.pulse, options: .repeating, isActive: active && !Motion.reduced)
                        .foregroundStyle(Color.notchAccent.opacity(0.85))
                    if active {
                        ShimmerText(text: String(format: L("Debating… %d contributions"), steps.count), size: max(11, size - 3))
                    } else {
                        Text(String(format: L("Debate · %d contributions"), steps.count)
                             + (seconds.map { " · " + ThinkingView.duration($0) } ?? ""))
                            .font(.system(size: max(11, size - 3), weight: .medium)).foregroundStyle(.ink.opacity(0.55))
                    }
                    Image(systemName: "chevron.right").font(.system(size: max(9, size - 6), weight: .bold))
                        .foregroundStyle(.ink.opacity(0.4)).rotationEffect(.degrees(open ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.notch)
            .help(open ? L("Hide the exchange") : L("Show the exchange between the models"))
            if open {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(steps) { step in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                if let icon = AppIcons.icon(step.agent == "Codex" ? "com.openai.codex" : "com.anthropic.claudefordesktop") {
                                    Image(nsImage: icon).resizable().frame(width: 14, height: 14)
                                }
                                Text("\(L(step.agent)) · \(L(step.phase))").font(.system(size: max(11, size - 3), weight: .semibold))
                                if let model = step.model, !model.isEmpty {
                                    Text(model).font(.system(size: max(10, size - 4))).foregroundStyle(.ink.opacity(0.45))
                                }
                            }
                            .foregroundStyle(.ink.opacity(0.7))
                            if active {
                                Text(step.text).font(.system(size: max(11, size - 2))).foregroundStyle(.ink.opacity(0.7))
                                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            } else {
                                MarkdownView(text: step.text, size: max(12, size - 2)).foregroundStyle(.ink.opacity(0.8))
                            }
                        }
                        .padding(.leading, 10)
                        .overlay(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 1)
                                .fill(step.agent == "Codex" ? Color.codexColor.opacity(0.6)
                                      : step.agent == "Synthesis" ? Color.notchAccent.opacity(0.6)
                                      : Color.claudeColor.opacity(0.6))
                                .frame(width: 2)
                        }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

/// Tokens of an answer, beside the model: "12 K tokens · 84 % cached"; orange with a warning when it used much more
/// of the limit than usual (the explanation is in the tooltip).
struct TokenChip: View {
    let tokens: TurnTokens
    let alert: String?

    var body: some View {
        HStack(spacing: 3) {
            if alert != nil { Image(systemName: "exclamationmark.triangle.fill") }
            Text(String(format: L("%@ tokens · %d %% cached"), tokens.total.formatted(.number.notation(.compactName)),
                        Int((tokens.cacheShare * 100).rounded())))
                .monospacedDigit()
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(alert != nil ? Color.notchWarning : .ink.opacity(0.4))
        .help(alert ?? String(format: L("Read %@ (%@ from the cache) · wrote %@"), tokens.input.formatted(), tokens.cached.formatted(),
                                tokens.output.formatted()))
    }
}

/// Under the answer being written: a small spinner, the current step with a sweeping highlight, and the time spent.
/// Only exists while the agent works; the one-second clock stops with it.
struct WorkingLine: View {
    let activity: String?
    let since: Date
    @Environment(\.chatTextSize) private var size

    var body: some View {
        HStack(spacing: 8) {
            WorkingRing(lineWidth: 1.8, glow: false).frame(width: 13, height: 13)
            ShimmerText(text: activity ?? L("Working…"), size: max(12, size - 2)).id(activity)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = max(0, Int(context.date.timeIntervalSince(since)))
                Text(seconds < 60 ? "\(seconds) s" : "\(seconds / 60) min \(seconds % 60) s")
                    .font(.system(size: max(11, size - 3)).monospacedDigit())
                    .foregroundStyle(.ink.opacity(0.4))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: activity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(activity ?? L("Working…"))
    }
}

/// A soft ring of the accent and secondary colors turning around a control while the chat works (the stop button,
/// the working line). Still, as a plain ring, when the system asks to reduce motion.
struct WorkingRing: View {
    var lineWidth: CGFloat = 2.2
    var glow = true
    @State private var angle: Double = 0

    var body: some View {
        let gradient = AngularGradient(colors: [Color.notchAccent.opacity(0), Color.notchAccent, Color.notchSecondary,
                                                Color.notchAccent.opacity(0)], center: .center)
        ZStack {
            Circle().stroke(Color.notchAccent.opacity(0.15), lineWidth: lineWidth)
            Circle().stroke(gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(angle))
            if glow {
                Circle().stroke(gradient, lineWidth: lineWidth * 2.5)
                    .rotationEffect(.degrees(angle))
                    .blur(radius: 5).opacity(0.7)
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            guard !Motion.reduced else { return }
            withAnimation(.linear(duration: 1.8).repeatForever(autoreverses: false)) { angle = 360 }
        }
    }
}

/// Rewriting one of your messages, in place: Return (or ⌘Return) sends the new wording, Esc cancels.
struct MessageEditor: View {
    @Binding var text: String
    let size: CGFloat
    let onCancel: () -> Void
    let onSave: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            TextField("", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: size))
                .lineLimit(1...12)
                .focused($focused)
                .onKeyPress(keys: [.return], phases: .down) { press in
                    if press.modifiers.contains(.shift) || press.modifiers.contains(.option) {
                        NSApp.sendAction(#selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), to: nil, from: nil)
                        return .handled
                    }
                    onSave(); return .handled
                }
                .onExitCommand(perform: onCancel)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.ink.opacity(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.notchAccent.opacity(0.6), lineWidth: 1))
            HStack(spacing: 8) {
                Text(L("The answers after this message will be replaced.")).font(.system(size: 11)).foregroundStyle(.secondary)
                Button(L("Cancel"), action: onCancel).buttonStyle(.notch)
                Button(L("Send"), action: onSave).buttonStyle(.notch).foregroundStyle(Color.notchAccent)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .font(.system(size: 12))
        }
        .padding(.leading, 60)
        .onAppear { focused = true }
    }
}
