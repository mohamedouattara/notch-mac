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
                        if chat.messages.isEmpty {
                            Text("Posez une question. ⌥↩ pour aller à la ligne, Échap pour fermer.")
                                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.45))
                                .frame(maxWidth: .infinity, alignment: .center).padding(.top, 30)
                        }
                        ForEach(chat.messages) { message in
                            Bubble(message: message, typing: chat.state == .waiting && message.id == chat.messages.last?.id)
                                .id(message.id)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onChange(of: chat.messages.last?.text) { _, _ in
                    if let id = chat.messages.last?.id { proxy.scrollTo(id, anchor: .bottom) }
                }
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

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "bubble.left.and.text.bubble.right.fill").foregroundStyle(Color(nsColor: .systemPurple))
            Text(chat.label).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
            Spacer()
            if chat.auto {
                // Niveau d'exigence : évalué à chaque message, ou imposé ici.
                Menu {
                    Button { chat.forcedTier = nil } label: { Label("Automatique", systemImage: chat.forcedTier == nil ? "checkmark" : "") }
                    Divider()
                    ForEach(TaskTier.allCases) { t in
                        Button { chat.forcedTier = t } label: {
                            Label("\(t.title) (\(t.allowedModels.map(TaskRouter.modelTitle).joined(separator: " ou ")))",
                                  systemImage: chat.forcedTier == t ? "checkmark" : "")
                        }
                    }
                } label: {
                    Text(chat.forcedTier?.title ?? chat.tier?.title ?? "Niveau").font(.system(size: 11, weight: .semibold))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Niveau d'exigence : il fixe les modèles autorisés")
            }
            iconButton(chat.kept ? "bookmark.fill" : "bookmark", chat.kept ? "Conversation gardée" : "Garder cette conversation",
                       tint: chat.kept ? Color(nsColor: .systemYellow) : nil) { chat.toggleKeep() }
            iconButton("doc.on.doc", "Copier la dernière réponse") { chat.copyLast() }
            iconButton("xmark", "Fermer (Échap)") { chat.close() }
        }
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            iconButton("doc.on.clipboard", attach ? "Le presse-papiers sera joint" : "Joindre le presse-papiers",
                       tint: attach ? Color(nsColor: .controlAccentColor) : nil) { attach.toggle() }
            TextField("Demander…", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .lineLimit(1...4)
                .focused($focused)
                .onSubmit(send)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.1)))
            Button(action: send) {
                Image(systemName: chat.state == .waiting ? "ellipsis.circle.fill" : "arrow.up.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(draft.isEmpty || chat.state == .waiting ? .white.opacity(0.3) : Color(nsColor: .controlAccentColor))
            }
            .buttonStyle(.plain)
            .disabled(draft.isEmpty || chat.state == .waiting)
            .accessibilityLabel("Envoyer")
        }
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

/// Bulle de message : à droite et teintée pour vous, à gauche pour l'agent (points animés pendant l'attente).
struct Bubble: View {
    let message: ChatMessage
    let typing: Bool

    var body: some View {
        HStack {
            if message.role == .user { Spacer(minLength: 50) }
            Group {
                if message.text.isEmpty && typing {
                    Image(systemName: "ellipsis").symbolEffect(.variableColor.iterative, options: .repeating, isActive: !Motion.reduced)
                        .foregroundStyle(.white.opacity(0.7)).padding(.vertical, 3)
                } else {
                    Text((try? AttributedString(markdown: message.text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                         ?? AttributedString(message.text))
                        .textSelection(.enabled)
                }
            }
            .font(.system(size: 12.5))
            .foregroundStyle(.white)
            .padding(.horizontal, 11).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(message.role == .user ? Color(nsColor: .controlAccentColor) : .white.opacity(0.12)))
            if message.role == .assistant { Spacer(minLength: 50) }
        }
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
