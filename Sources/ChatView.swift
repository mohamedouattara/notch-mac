import SwiftUI
import AppKit
import Carbon

/// Conversation dans l'île, à la façon de Messages : vos messages à droite, les réponses à gauche, au fil de l'eau.
struct ChatView: View {
    @ObservedObject var chat: ChatSession
    @State private var draft = ""
    @State private var attach = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 8) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if chat.messages.isEmpty { EmptyChat() }
                        ForEach(chat.messages) { message in
                            let isLast = message.id == chat.messages.last?.id
                            VStack(alignment: .leading, spacing: 4) {
                                Bubble(message: message, typing: chat.state == .waiting && isLast)
                                if message.role == .assistant, !message.text.isEmpty, !(chat.state == .waiting && isLast) {
                                    MessageFooter(message: message, isLast: isLast, chat: chat)
                                }
                            }
                            .id(message.id)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onChange(of: chat.messages.last?.text) { _, _ in
                    // Réponse issue d'un débat : on se place au début (badge, réponse), sinon on suit la fin du texte.
                    guard let last = chat.messages.last else { return }
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(last.id, anchor: last.debate != nil ? .top : .bottom) }
                }
                .onChange(of: chat.state) { _, state in
                    // Answer finished: reveal its footer (model, duration, actions).
                    guard state == .idle, let last = chat.messages.last, last.debate == nil else { return }
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
            if let activity = chat.activity {
                HStack(spacing: 6) {
                    if chat.depth != .quick || chat.engineRunning {
                        AgentPair(active: chat.state == .waiting)
                    } else {
                        Image(systemName: "globe").foregroundStyle(Color(nsColor: .systemBlue))
                    }
                    Text(activity).font(.system(size: 11)).foregroundStyle(.white.opacity(0.8))
                }
            }
            if let notice = chat.notice {
                Label(notice, systemImage: "info.circle")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)).lineLimit(2)
                    .transition(.opacity)
            }
            if case .failed(let message) = chat.state {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11)).foregroundStyle(Color(nsColor: .systemRed)).lineLimit(2)
            }
            inputBar
        }
        .padding(.vertical, 8)
        .onAppear { focused = true }
        .onChange(of: chat.open) { _, open in if open { focused = true } }
        .onExitCommand { chat.close() }
    }

    /// En-tête sur deux lignes : modèle utilisé et fermeture, puis les commandes de la conversation.
    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "bubble.left.and.text.bubble.right.fill").foregroundStyle(Color(nsColor: .systemPurple))
                Text(chat.label).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                iconButton("xmark", L("Close (Esc)")) { chat.close() }
            }
            HStack(spacing: 6) {
                if chat.auto { tierMenu }
                labelButton(chat.webAccess ? "globe.americas.fill" : "globe", "Web",
                            help: chat.webAccess ? L("Web on: the agent can search and read pages") : L("Give web access (slower answers)"),
                            tint: chat.webAccess ? Color(nsColor: .systemBlue) : nil) { chat.toggleWeb() }
                labelButton(chat.kept ? "bookmark.fill" : "bookmark", chat.kept ? L("Saved") : L("Save"),
                            help: chat.kept ? L("Conversation saved in history (click to remove)") : L("Save this conversation in history"),
                            tint: chat.kept ? Color(nsColor: .systemYellow) : nil) { chat.toggleKeep() }
                historyMenu
                Spacer(minLength: 0)
                labelButton("doc.on.doc", L("Copy"), help: L("Copy the last answer")) { chat.copyLast() }
            }
        }
    }

    /// Niveau d'exigence : évalué à chaque message, ou imposé ici.
    private var tierMenu: some View {
        Menu {
            Button { chat.forcedTier = nil } label: { Label(L("Automatic"), systemImage: chat.forcedTier == nil ? "checkmark" : "") }
            Divider()
            ForEach(TaskTier.allCases) { t in
                Button { chat.forcedTier = t } label: {
                    Label("\(t.title) (\(t.allowedModels.map(TaskRouter.modelTitle).joined(separator: " ou ")))",
                          systemImage: chat.forcedTier == t ? "checkmark" : "")
                }
            }
        } label: {
            Label(chat.forcedTier?.title ?? chat.tier?.title ?? L("Level"), systemImage: "dial.medium")
                .font(.system(size: 11, weight: .semibold))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(L("Demand level: sets which models are allowed"))
    }

    /// Profondeur : Rapide, Vérifié, Débat (⌘1, ⌘2, ⌘3), comme un sélecteur segmenté iOS.
    private var depthPicker: some View {
        HStack(spacing: 2) {
            ForEach(Array(AnswerDepth.allCases.enumerated()), id: \.element) { index, d in
                Button { chat.depth = d } label: {
                    Text(d.title).font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .foregroundStyle(chat.depth == d ? .black : .white.opacity(0.75))
                        .background(Capsule().fill(chat.depth == d ? Color.white.opacity(0.9) : .clear))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                .help("\(d.detail) (⌘\(index + 1))")
            }
        }
        .padding(2)
        .background(Capsule().fill(.white.opacity(0.1)))
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: chat.depth)
    }

    private var inputBar: some View {
        VStack(alignment: .leading, spacing: 6) {
        HStack {
            depthPicker
            Spacer(minLength: 6)
            LocalBadge()
        }
        HStack(spacing: 8) {
            iconButton("doc.on.clipboard", attach ? L("The clipboard will be attached") : L("Attach the clipboard"),
                       tint: attach ? Color(nsColor: .controlAccentColor) : nil) { attach.toggle() }
            TextField(L("Ask…"), text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .lineLimit(1...4)
                .focused($focused)
                .onSubmit(send)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.1)))
            // Send, or stop while an answer is being written (as in current chat apps).
            Button { chat.state == .waiting ? chat.stop() : send() } label: {
                Image(systemName: chat.state == .waiting ? "stop.circle.fill" : "arrow.up.circle.fill")
                    .font(.system(size: 22))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(chat.state == .waiting ? .white.opacity(0.85)
                                     : draft.isEmpty ? .white.opacity(0.3) : Color(nsColor: .controlAccentColor))
            }
            .buttonStyle(.plain)
            .disabled(draft.isEmpty && chat.state != .waiting)
            .help(chat.state == .waiting ? L("Stop") : L("Send"))
            .accessibilityLabel(chat.state == .waiting ? L("Stop") : L("Send"))
        }
        }
    }

    /// Historique : conversations gardées (reprise avec leur contexte) et dossier où elles sont enregistrées.
    private var historyMenu: some View {
        Menu {
            if chat.saved.isEmpty {
                Text(L("No saved conversations"))
            } else {
                ForEach(chat.saved.prefix(15)) { c in
                    Button(c.title) { chat.resume(c) }
                }
            }
            Divider()
            Button(L("Show folder in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([ChatSession.storeFolder.appendingPathComponent("conversations.json")])
            }
        } label: {
            Label(L("History"), systemImage: "clock.arrow.circlepath").font(.system(size: 11, weight: .semibold))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(L("Saved conversations"))
    }

    private func labelButton(_ symbol: String, _ title: String, help: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.system(size: 11, weight: .semibold))
                .lineLimit(1).fixedSize()
                .foregroundStyle(tint ?? .white.opacity(0.75))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Capsule().fill(.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private func send() {
        let text = draft
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        draft = ""
        chat.send(text, attachClipboard: attach)
        attach = false
    }

    private func iconButton(_ symbol: String, _ help: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint ?? .white.opacity(0.7))
                .frame(width: 24, height: 24)
                .background(Circle().fill(.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Message, as in current chat apps: your messages in a tinted bubble on the right; answers full width,
/// without a bubble, rendered as Markdown (headings, lists, tables, code), with animated dots while waiting.
struct Bubble: View {
    let message: ChatMessage
    let typing: Bool

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 60)
                Text(message.text)
                    .font(.system(size: 12.5)).foregroundStyle(.white).textSelection(.enabled)
                    .padding(.horizontal, 11).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(nsColor: .controlAccentColor)))
            }
        } else if message.text.isEmpty && typing {
            Image(systemName: "ellipsis").symbolEffect(.variableColor.iterative, options: .repeating, isActive: !Motion.reduced)
                .font(.system(size: 14, weight: .bold)).foregroundStyle(.white.opacity(0.7)).padding(.vertical, 4)
        } else {
            VStack(alignment: .leading, spacing: 7) {
                if let debate = message.debate { DebateBadge(result: debate) }
                MarkdownView(text: message.text)
                if let debate = message.debate { DebateDetails(result: debate) }
            }
            .font(.system(size: 12.5))
            .foregroundStyle(.white)
            .textSelection(.enabled)
            .padding(.trailing, 6)
        }
    }
}

/// Under each answer: the model(s) that produced it, the duration, and actions (copy, regenerate, second opinion).
struct MessageFooter: View {
    let message: ChatMessage
    let isLast: Bool
    @ObservedObject var chat: ChatSession
    @State private var copied = false

    var body: some View {
        HStack(spacing: 10) {
            ModelChip(names: message.debate?.models ?? message.model.map { [$0] } ?? [],
                      seconds: message.debate?.seconds ?? message.seconds)
            Spacer(minLength: 4)
            action(copied ? "checkmark" : "doc.on.doc", L("Copy")) {
                chat.copy(message)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
            }
            if isLast {
                action("arrow.clockwise", L("Regenerate")) { chat.regenerate() }
                if message.debate == nil {
                    action("person.2.badge.gearshape", L("Second opinion")) { chat.secondOpinion() }
                }
            }
        }
        .padding(.bottom, 4)
    }

    private func action(_ symbol: String, _ help: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 20, height: 20)
        }
        .buttonStyle(.plain)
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
                if index > 0 { Text("+").foregroundStyle(.white.opacity(0.35)) }
                if let icon = AppIcons.icon(name.hasPrefix("Claude") ? "com.anthropic.claudefordesktop" : "com.openai.codex") {
                    Image(nsImage: icon).resizable().frame(width: 12, height: 12)
                }
                Text(name).lineLimit(1)
            }
            if let seconds { Text(String(format: "· %.1f s", seconds)).foregroundStyle(.white.opacity(0.4)) }
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(.white.opacity(0.55))
    }
}

/// Reminder that everything runs through the agent CLIs installed on this Mac, with your subscriptions.
struct LocalBadge: View {
    var body: some View {
        Label(L("Local CLIs · no API key"), systemImage: "lock.laptopcomputer")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Color(nsColor: .systemGreen).opacity(0.9))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Capsule().fill(Color(nsColor: .systemGreen).opacity(0.14)))
            .help(L("Answers come from Claude Code and Codex CLIs running on this Mac, with your Claude and ChatGPT subscriptions. No API key, no credits."))
    }
}

/// Empty conversation: what Notch can do, and how.
struct EmptyChat: View {
    var body: some View {
        VStack(spacing: 8) {
            AgentPair(active: false).scaleEffect(1.4).padding(.bottom, 4)
            Text(L("Ask anything")).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
            Text(L("Claude Code and Codex, through the CLIs on this Mac. Quick, Verified or Debate. Markdown, web, English or French."))
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)).multilineTextAlignment(.center)
            Text(L("⌥↩ new line · ⌘1 ⌘2 ⌘3 depth · Esc close"))
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.35))
        }
        .frame(maxWidth: .infinity).padding(.top, 24).padding(.horizontal, 20)
    }
}

/// Raccourci clavier global (⌃⌥Espace par défaut), sans autorisation d'accessibilité (API Carbon des raccourcis).
final class GlobalHotKey {
    private var ref: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void

    init(keyCode: UInt32 = UInt32(kVK_Space), modifiers: UInt32 = UInt32(controlKey | optionKey), action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { hotKey.action() }
            return noErr
        }, 1, &spec, context, &handlerRef)
        let id = EventHotKeyID(signature: OSType(0x4E544348), id: 1)   // « NTCH »
        RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref)
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}

/// Panneau qui peut recevoir le clavier sans activer l'application (comme Spotlight).
final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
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
                .foregroundStyle(.white.opacity(0.55))
        }
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundStyle(result.agreement ? Color(nsColor: .systemGreen) : Color(nsColor: .systemOrange))
    }
}

/// Désaccords restants (toujours visibles) et « Voir le débat » (étapes dépliables).
struct DebateDetails: View {
    let result: DebateResult
    @State private var expanded = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let d = result.disagreements, !d.isEmpty, !result.agreement {
                Label(String(d.prefix(400)), systemImage: "arrow.triangle.branch")
                    .font(.system(size: 11)).foregroundStyle(Color(nsColor: .systemOrange).opacity(0.9))
            }
            DisclosureGroup(isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(result.steps) { step in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text("\(step.agent) · \(L(step.phase))").font(.system(size: 10.5, weight: .bold))
                                if let model = step.model { Text(model).font(.system(size: 10)).foregroundStyle(.white.opacity(0.45)) }
                            }
                            .foregroundStyle(.white.opacity(0.6))
                            MarkdownView(text: step.text, size: 11).foregroundStyle(.white.opacity(0.8))
                        }
                    }
                }
                .padding(.top, 4)
            } label: {
                Text(L("View the debate")).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
            }
        }
    }
}
