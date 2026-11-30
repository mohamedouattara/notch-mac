import AppKit
import SwiftUI

extension ActivityStatus {
    /// Couleurs système d'Apple : mêmes teintes que macOS, adaptées automatiquement (contraste augmenté…).
    var color: Color {
        switch self {
        case .working: Color(nsColor: .systemBlue)
        case .waiting: Color(nsColor: .systemOrange)
        case .done: Color(nsColor: .systemGreen)
        case .warning: Color(nsColor: .systemYellow)
        case .error: Color(nsColor: .systemRed)
        case .info: .ink.opacity(0.75)
        }
    }
}

/// Réglage Accessibilité « Réduire les animations » : fondus simples au lieu des ressorts et effets de symboles.
enum Motion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}

/// L'île : repliée, elle épouse l'encoche et n'affiche que deux « ailes » discrètes ;
/// ouverte, elle déroule les activités. Une seule forme s'anime (taille et rayons) et découpe son contenu,
/// qui se révèle avec un léger flou, comme les îles d'Apple. Fond noir pur pour se fondre dans l'encoche.
struct IslandView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var store: ActivityStore
    @ObservedObject var ai: AISession
    @ObservedObject var chat: ChatSession
    @ObservedObject var media: NowPlayingService
    let onAction: (URL) -> Void
    /// System appearance, read outside the island's own color scheme.
    @Environment(\.colorScheme) private var systemScheme
    @AppStorage(IslandAppearance.key) private var appearance = IslandAppearance.system
    @AppStorage(AccentChoice.key) private var accentChoice = AccentChoice.violet
    let onDismiss: (String) -> Void
    let onChat: () -> Void
    let onChatResize: (ChatResize) -> Void
    /// The clipboard proposal was used: the island stops treating it as a proposal.
    var onClipboardDone: () -> Void = {}

    private var visibleIDs: Set<String> { Set(store.visible.map(\.id)) }
    private var ordered: [Activity] {
        let visible = visibleIDs
        let others = store.activities.filter { !$0.isAgentRequest }
        return store.agentRequests + others.filter { visible.contains($0.id) } + others.filter { !visible.contains($0.id) }
    }

    private var detailActivity: Activity? { model.peeking.flatMap { store.activity($0.id) } ?? store.agentRequests.first }
    private var size: CGSize {
        model.islandSize(visibleCount: store.visible.count, totalCount: store.activities.count,
                         detailHeight: IslandModel.detailHeight(detailActivity))
    }

    var body: some View {
        let top = model.topRadius
        let bottom: CGFloat = model.expanded ? 28 : 10
        let floating = model.geometry.hasNotch ? 0 : model.resting ? 1 : NotchGeometry.floatingGap
        // Without a notch: a capsule when closed (the radius is capped at half the height), a rounded panel when open.
        let shape = NotchShape(topRadius: top, bottomRadius: floating > 0 ? (model.expanded ? 24 : 100) : bottom,
                               floating: floating)

        ZStack(alignment: .top) {
            if model.expanded {
                expandedContent
                    .transition(.blurReplace.combined(with: ScaleTransition(0.9, anchor: .top)))
            } else if !store.visible.isEmpty {
                wings.transition(.blurReplace)
            } else if model.mediaWings, let info = media.info {
                MediaWings(info: info, height: model.geometry.compactHeight).transition(.blurReplace)
            }
        }
        .padding(.horizontal, top)                 // le contenu reste entre les raccords concaves
        .padding(.top, floating)
        .frame(width: size.width + top * 2, height: size.height, alignment: .top)
        .background(shape.fill(.islandBackground))
        .overlay {
            // A hairline keeps the black capsule visible on a dark menu bar or wallpaper.
            if floating > 0 { shape.stroke(.white.opacity(model.expanded ? 0.1 : 0.3), lineWidth: 2) }   // half of it shows, inside the clip
        }
        .clipShape(shape)                          // le contenu est révélé par la forme qui grandit
        .shadow(color: .black.opacity(model.expanded ? 0.45 : floating > 0 ? 0.35 : 0), radius: model.expanded ? 22 : 5,
                y: model.expanded ? 10 : 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, model.expanded ? appearance.scheme(system: systemScheme) : .dark)
    }

    // MARK: Replié : deux ailes autour de l'encoche

    private var wings: some View {
        let requests = store.visible.prefix(while: \.isAgentRequest)
        let top = store.visible.first
        let others = Array(store.visible.dropFirst().prefix(3))
        return HStack(spacing: 0) {
            if let top {
                ActivityGlyph(activity: top, size: 18, animated: false)
                    .frame(width: IslandModel.wing)
            }
            Spacer(minLength: 0)
            // Une pastille par autre activité, dans sa couleur ; sinon, celle de l'activité prioritaire.
            HStack(spacing: 3) {
                if requests.count > 1 {
                    Text(requests.count > 9 ? "9+" : "\(requests.count)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.orange)
                } else if model.mediaWings, let info = media.info {
                    Artwork(info: info, size: 16)
                } else if let top, let progress = top.progress {
                    ZStack {
                        Circle().stroke(.ink.opacity(0.2), lineWidth: 2.2)
                        Circle().trim(from: 0, to: min(max(progress, 0), 1))
                            .stroke(top.style.color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 14, height: 14)
                    .animation(.easeOut(duration: 0.3), value: progress)
                } else if others.isEmpty, let top {
                    Circle().fill(top.style.color).frame(width: 7, height: 7)
                } else {
                    ForEach(others) { a in Circle().fill(a.style.color).frame(width: 6, height: 6) }
                }
            }
            .frame(width: IslandModel.wing)
        }
        .frame(height: model.geometry.compactHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(requests.isEmpty ? (top.map { "\($0.title), \($0.subtitle ?? "")" } ?? "")
                            : String(format: L("Agent requests waiting: %d"), requests.count))
    }

    // MARK: Ouvert : liste des activités

    private var expandedContent: some View {
        VStack(spacing: 0) {
            // The camera's band under a notch; on a floating panel, only a margin (the gap is already above).
            Color.clear.frame(height: model.geometry.hasNotch ? model.geometry.notch.height : 12)
            if model.clipboardPeek && !(chat.open && !chat.detached) && !ai.isShowing && model.peeking == nil {
                // Text just copied: the card alone, then the island folds after the chosen time.
                ClipboardCard(onAction: { ai.run($0); ClipboardWatcher.shared.dismiss(); onClipboardDone() },
                              onAsk: {
                                  let image = ClipboardWatcher.shared.imageURL
                                  onChat(); onClipboardDone()
                                  if let image { chat.droppedFiles.append(image); ClipboardWatcher.shared.dismiss() }
                              },
                              onImageAction: { action, url in
                                  onChat(); onClipboardDone()
                                  chat.send(action.prompt, attachClipboard: false, attachments: [url])
                                  ClipboardWatcher.shared.dismiss()
                              })
                    .padding(.horizontal, 12).padding(.top, 6)
            } else if chat.open && !chat.detached && model.peeking == nil {
                ChatView(chat: chat, onResize: onChatResize).frame(height: max(1, model.chatSize.height - 8))
            } else if ai.isShowing && model.peeking == nil {
                AIResultView(ai: ai).frame(height: IslandModel.aiResultHeight)
            } else if let peek = model.peeking {
                if let activity = store.activity(peek.id) {
                    row(activity, quiet: false)
                    RequestDetail(activity: activity)
                }
            } else {
                activities
            }
            if model.peeking == nil && !ai.isShowing && !(chat.open && !chat.detached) {
                if model.clipboardCard {
                    ClipboardCard(onAction: { ai.run($0); ClipboardWatcher.shared.dismiss() },
                                  onImageAction: { action, url in
                                      onChat()
                                      chat.send(action.prompt, attachClipboard: false, attachments: [url])
                                      ClipboardWatcher.shared.dismiss()
                                  }, compact: true)
                        .padding(.horizontal, 12).padding(.top, 4)
                        .frame(height: IslandModel.clipboardHeight)
                }
                AIBar(ai: ai, onChat: onChat).frame(height: IslandModel.aiBarHeight)
            }
        }
        .padding(.horizontal, 16)
        .frame(width: size.width)
    }

    private var activities: some View {
        let list = ordered
        let visible = visibleIDs
        let mediaInfo = model.mediaCard ? media.info : nil
        let count = min(list.count, IslandModel.rowLimit(media: mediaInfo != nil))
        let pinned = list.first.flatMap { $0.isAgentRequest ? $0 : nil }
        let remaining = list.dropFirst(pinned == nil ? 0 : 1)
        let rows = count - (pinned == nil ? 0 : 1)
        return Group {
            if list.isEmpty && mediaInfo == nil {
                Text(L("Ask a question or analyze a file"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.ink.opacity(0.62))
                    .frame(height: IslandModel.rowHeight)
            } else {
                VStack(spacing: 0) {
                    if let pinned {
                        row(pinned, quiet: false)
                        RequestDetail(activity: pinned)
                    }
                    if let mediaInfo {
                        NowPlayingCard(info: mediaInfo, service: media).frame(height: IslandModel.mediaCardHeight)
                    }
                    if rows > 0 {
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(remaining) { activity in
                                    row(activity, quiet: !visible.contains(activity.id) && !activity.isAgentRequest)
                                }
                            }
                        }
                        .scrollDisabled(rows == remaining.count)
                        .frame(height: CGFloat(rows) * IslandModel.rowHeight)
                    }
                }
            }
        }
    }

    private func row(_ activity: Activity, quiet: Bool) -> some View {
        ActivityRow(activity: activity, onAction: onAction, onDismiss: onDismiss)
            .opacity(quiet ? 0.55 : 1)
            .frame(height: IslandModel.rowHeight)
    }
}

/// The whole command behind a permission request, selectable and scrollable, so nobody has to open the terminal
/// to know what they are about to allow. A hint lists the keyboard shortcuts.
struct RequestDetail: View {
    let activity: Activity

    var body: some View {
        if let text = activity.detail, !text.isEmpty {
            let canDecide = activity.actions.contains { $0.url.hasPrefix("notch://permission") }
            VStack(alignment: .leading, spacing: 4) {
                ScrollView(.vertical, showsIndicators: true) {
                    Text(text)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.ink.opacity(0.9))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .frame(height: IslandModel.detailHeight(activity) - 22)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.ink.opacity(0.08)))
                Text(canDecide ? L("⌃⌥A to focus · ⌘↩ Allow · ⌘⌫ Deny") : "")
                    .font(.system(size: 10)).foregroundStyle(.ink.opacity(0.45))
                    .frame(height: 14)
            }
            .padding(.bottom, 4)
            .accessibilityLabel(text)
        }
    }
}

/// Une activité : symbole animé selon l'état, titre, détail, durée, bouton principal.
struct ActivityRow: View {
    let activity: Activity
    let onAction: (URL) -> Void
    let onDismiss: (String) -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 11) {
            ActivityGlyph(activity: activity, size: 30, animated: true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(activity.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.ink).lineLimit(1)
                    if activity.actions.count < 3 { TimelineView(.everyMinute) { _ in
                        Text(elapsed(activity.since)).font(.system(size: 11)).foregroundStyle(.ink.opacity(0.45)).monospacedDigit()
                    } }
                }
                if let subtitle = activity.subtitle {
                    Text(subtitle).font(.system(size: 11.5)).foregroundStyle(activity.status == .waiting ? activity.style.color : .ink.opacity(0.62))
                        .lineLimit(1)
                }
                if let progress = activity.progress {
                    ProgressView(value: min(max(progress, 0), 1)).progressViewStyle(.linear).tint(activity.style.color)
                        .controlSize(.mini).frame(maxWidth: 220)
                }
            }
            Spacer(minLength: 6)

            ForEach(activity.actions.prefix(3), id: \.self) { action in
                if let url = URL(string: action.url) { ActionButton(action: action, highlighted: hovering) { onAction(url) } }
            }
            Button { onDismiss(activity.id) } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.ink.opacity(0.5))
                    .frame(width: 18, height: 18).background(Circle().fill(.ink.opacity(hovering ? 0.12 : 0)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Hide"))
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        // Tap anywhere on the row: open the app (or terminal) behind the activity, like the Dynamic Island.
        .onTapGesture { if let url = activity.defaultURL { onAction(url) } }
        .help(activity.defaultURL != nil ? L("Click to open") : "")
    }

    private func elapsed(_ since: Date) -> String {
        let minutes = Int(Date().timeIntervalSince(since) / 60)
        if minutes < 1 { return L("just now") }
        return minutes >= 60 ? String(format: "%d h %02d", minutes / 60, minutes % 60) : "\(minutes) min"
    }
}

/// Glyphe d'une activité : icône native de l'application avec un badge d'état (comme les notifications d'iOS),
/// ou, sans application, le symbole de l'évènement dans un disque teinté.
struct ActivityGlyph: View {
    let activity: Activity
    let size: CGFloat
    let animated: Bool

    var body: some View {
        let style = activity.style
        if let icon = style.appIcon {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .overlay(alignment: .bottomTrailing) {
                    ZStack {
                        Circle().fill(style.color)
                        Image(systemName: style.symbol)
                            .font(.system(size: size * 0.27, weight: .bold))
                            .foregroundStyle(.ink)
                            .modifier(StatusEffects(status: activity.status, enabled: animated))
                    }
                    .frame(width: size * 0.5, height: size * 0.5)
                    .overlay(Circle().stroke(.islandBackground, lineWidth: size > 20 ? 2 : 1.2))
                    .offset(x: size * 0.12, y: size * 0.12)
                }
        } else {
            ZStack {
                Circle().fill(style.color.opacity(0.2))
                Image(systemName: style.symbol)
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(style.color)
                    .modifier(StatusEffects(status: activity.status, enabled: animated))
            }
            .frame(width: size, height: size)
        }
    }
}

/// Effets de symbole selon l'état : pulsation (attend), couleur progressive (travaille), rebond (terminé).
/// Désactivés repliés et avec « Réduire les animations ».
struct StatusEffects: ViewModifier {
    let status: ActivityStatus
    let enabled: Bool

    func body(content: Content) -> some View {
        let on = enabled && !Motion.reduced
        content
            .symbolEffect(.pulse, options: .repeating, isActive: on && status == .waiting)
            .symbolEffect(.variableColor.iterative, options: .repeating, isActive: on && status == .working)
            .symbolEffect(.bounce, value: on && status == .done)
    }
}

/// Bouton d'activité : plein (principal), rouge (destructif) ou neutre, à la façon des notifications macOS.
struct ActionButton: View {
    let action: ActivityAction
    let highlighted: Bool
    let perform: () -> Void

    var body: some View {
        Button(action: perform) {
            // « Terminal » en icône seule, comme dans les barres d'outils macOS : la place va au titre.
            Group {
                if action.label == "Terminal" {
                    Image(systemName: "apple.terminal").font(.system(size: 11.5, weight: .semibold))
                } else {
                    Text(action.label).font(.system(size: 11.5, weight: .semibold))
                }
            }
                .padding(.horizontal, 10).padding(.vertical, 5)
                .foregroundStyle(action.style == "destructive" ? Color(nsColor: .systemRed) : .ink)
                .background(Capsule().fill(action.style == "primary" ? Color(nsColor: .controlAccentColor)
                                           : .ink.opacity(highlighted ? 0.2 : 0.13)))
        }
        .buttonStyle(.plain)
        .help(action.label)
        .accessibilityLabel(action.label)
    }
}

/// Barre d'actions IA : chaque bouton agit sur le texte du presse-papiers.
struct AIBar: View {
    @ObservedObject var ai: AISession
    let onChat: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onChat) {
                Label(L("Open chat"), systemImage: "bubble.left.and.text.bubble.right.fill")
                    .font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize()
                    .foregroundStyle(.ink).padding(.horizontal, 11).padding(.vertical, 6)
                    .background(Capsule().fill(Color.notchAccent.opacity(0.85)))
            }
            .buttonStyle(.plain)
            .help(L("Chat (⌃⌥Space)"))
            Spacer(minLength: 0)
            // Agent des prochaines actions : un clic bascule entre Codex et Claude Code.
            Button { ai.cycleAgent() } label: {
                HStack(spacing: 4) {
                    if ai.auto {
                        Image(systemName: "bolt.fill").font(.system(size: 10)).foregroundStyle(Color.notchAccent)
                    } else if let icon = AppIcons.icon(ai.agent.appBundle) {
                        Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                    }
                    Text(ai.chipLabel).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.ink.opacity(0.5))
                }
                .foregroundStyle(.ink)
                .padding(.horizontal, 7).padding(.vertical, 4)
                .background(Capsule().fill(.ink.opacity(0.16)))
            }
            .buttonStyle(.plain)
            .help(L("Automatic (fastest) → Claude Code → Codex. Click to change."))
            // Quick actions work on the clipboard: they are in the clipboard card above when text was copied.
        }
        .padding(.top, 6)
    }
}

/// Réponse de l'IA, affichée au fil de l'eau ; l'île reste ouverte jusqu'à « Fermer ».
struct AIResultView: View {
    @ObservedObject var ai: AISession

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: ai.action?.symbol ?? "sparkles").foregroundStyle(Color(nsColor: .systemPurple))
                Text(ai.action?.title ?? "").font(.system(size: 13, weight: .semibold)).foregroundStyle(.ink)
                Text(ai.runLabel).font(.system(size: 11)).foregroundStyle(.ink.opacity(0.45)).lineLimit(1)
                Spacer()
                if ai.state == .running { ProgressView().controlSize(.small) }
            }
            ScrollView {
                Group {
                    if case .failed(let message) = ai.state {
                        Text(message).foregroundStyle(Color(nsColor: .systemRed))
                    } else {
                        MarkdownView(text: ai.text, highlightCode: ai.state != .running)
                            .foregroundStyle(.ink.opacity(0.92))
                    }
                }
                .font(.system(size: 12.5))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                Spacer()
                if ai.state == .done {
                    ActionButton(action: ActivityAction(label: L("Copy"), url: "", style: "primary"), highlighted: false) { ai.copy() }
                }
                ActionButton(action: ActivityAction(label: ai.state == .running ? L("Stop") : L("Close"), url: ""), highlighted: false) { ai.cancel() }
            }
        }
        .padding(.vertical, 8)
    }
}
