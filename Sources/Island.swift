import AppKit
import SwiftUI
import Combine

/// Forme de l'encoche : bord supérieur droit, raccords concaves en haut (comme l'encoche matérielle qui « coule »
/// dans le bord de l'écran) et arrondis continus en bas. Les deux rayons s'animent pendant l'ouverture.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let t = min(topRadius, rect.width / 4), b = min(bottomRadius, rect.height / 2)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t, y: rect.minY + t), control: CGPoint(x: rect.minX + t, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + t, y: rect.maxY - b))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t + b, y: rect.maxY), control: CGPoint(x: rect.minX + t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t - b, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - t, y: rect.maxY - b), control: CGPoint(x: rect.maxX - t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY + t))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - t, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

/// Dimensions de l'encoche (ou de la pastille dessinée sur un écran sans encoche).
struct NotchGeometry: Equatable {
    var screenFrame: CGRect
    var notch: CGSize
    var hasNotch: Bool

    static func current() -> NotchGeometry {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
        let frame = screen.frame
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            return NotchGeometry(screenFrame: frame, notch: CGSize(width: frame.width - left.width - right.width,
                                                                  height: screen.safeAreaInsets.top), hasNotch: true)
        }
        let menuBar = max(frame.maxY - screen.visibleFrame.maxY, 24)
        return NotchGeometry(screenFrame: frame, notch: CGSize(width: 190, height: menuBar), hasNotch: false)
    }
}

/// État d'affichage partagé entre la fenêtre (AppKit) et la vue (SwiftUI).
@MainActor
final class IslandModel: ObservableObject {
    @Published var geometry = NotchGeometry.current()
    @Published var expanded = false
    /// Activité montrée seule pendant un aperçu automatique (nouvelle demande, tâche terminée…).
    @Published var peeking: Activity?

    static let expandedWidth: CGFloat = 470
    static let wing: CGFloat = 34
    static let rowHeight: CGFloat = 52

    static let maxRows = 6
    static let aiBarHeight: CGFloat = 40
    static let aiResultHeight: CGFloat = 280
    static let chatHeight: CGFloat = 380
    /// Conversation ouverte : l'île prend la hauteur de la conversation et reste ouverte.
    @Published var chatShowing = false
    /// Réponse IA affichée : l'île reste ouverte et prend la hauteur du panneau de réponse.
    @Published var aiShowing = false
    /// Media playing: artwork and bars around the folded notch.
    @Published var mediaWings = false
    /// Media loaded (playing or paused): card at the top of the open island.
    @Published var mediaCard = false
    static let mediaCardHeight: CGFloat = 92

    static func rowLimit(media: Bool) -> Int { maxRows - (media ? 1 : 0) }

    /// Taille de l'île (hors raccords concaves). Repliée : ailes seulement s'il reste des notifications visibles ;
    /// ouverte : toutes les activités récentes (6 lignes au plus).
    func islandSize(visibleCount: Int, totalCount: Int) -> CGSize {
        let g = geometry.notch
        if expanded {
            if chatShowing && peeking == nil {
                return CGSize(width: IslandModel.expandedWidth, height: g.height + IslandModel.chatHeight)
            }
            if aiShowing && peeking == nil {
                return CGSize(width: IslandModel.expandedWidth, height: g.height + IslandModel.aiResultHeight + 14)
            }
            let media = peeking == nil && mediaCard
            let rows = peeking != nil ? 1 : (media && totalCount == 0 ? 0 : max(min(totalCount, Self.rowLimit(media: media)), 1))
            let bar = peeking != nil ? 0 : IslandModel.aiBarHeight
            return CGSize(width: IslandModel.expandedWidth,
                          height: g.height + CGFloat(rows) * IslandModel.rowHeight + (media ? IslandModel.mediaCardHeight : 0) + bar + 18)
        }
        let wings = visibleCount == 0 && !mediaWings ? 0 : IslandModel.wing * 2
        return CGSize(width: g.width + wings, height: g.height)
    }
    var topRadius: CGFloat { expanded ? 16 : 7 }
}

/// Fenêtre de l'île, à la façon de BoringNotch : une fenêtre transparente de taille fixe qui ne bouge jamais ;
/// seule la forme s'anime à l'intérieur (aucun redimensionnement de fenêtre, donc aucune saccade).
///
/// Souris : la grande fenêtre ignore la souris par défaut (sinon elle bloquerait la barre des menus, même transparente).
/// Un capteur invisible, aux dimensions de l'île visible, détecte l'arrivée de la souris ; la grande fenêtre
/// devient alors cliquable, et une vérification légère (4 fois par seconde, seulement île ouverte) la referme
/// quand la souris s'éloigne.
@MainActor
final class IslandController {
    private let store: ActivityStore
    private let model = IslandModel()
    let ai = AISession()
    let chat = ChatSession()
    private let panel: NSPanel
    private let sensor: NSPanel
    private var cancellables: Set<AnyCancellable> = []
    private var interactive = false
    private var pending: DispatchWorkItem?
    private var peekEnd: DispatchWorkItem?
    private var pendingClose: DispatchWorkItem?
    private var keyboardOpen = false
    /// Île masquée depuis le menu (le bus continue de recevoir les activités).
    private(set) var isHidden = false
    /// Menu du clic droit sur l'île (fourni par l'app).
    var contextMenu: (() -> NSMenu)?

    /// Ressorts de BoringNotch : ouverture vive avec un léger rebond, fermeture sans rebond.
    /// Avec « Réduire les animations », un fondu court, comme macOS.
    static var openAnimation: Animation {
        Motion.reduced ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.8, blendDuration: 0)
    }
    static var closeAnimation: Animation {
        Motion.reduced ? .easeInOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 1.0, blendDuration: 0)
    }

    private static func makePanel(keyable: Bool = false) -> NSPanel {
        let style: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]
        let p = keyable ? KeyablePanel(contentRect: .zero, styleMask: style, backing: .buffered, defer: false)
                        : NSPanel(contentRect: .zero, styleMask: style, backing: .buffered, defer: false)
        p.becomesKeyOnlyIfNeeded = true
        p.isFloatingPanel = true
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.isMovable = false
        p.hidesOnDeactivate = false
        return p
    }

    init(store: ActivityStore) {
        self.store = store
        panel = Self.makePanel(keyable: true)
        sensor = Self.makePanel()
        // Une fenêtre totalement transparente est ignorée par macOS pour la souris (survol compris) :
        // 1 % d'opacité, invisible à l'œil, suffit pour recevoir les entrées et sorties de la souris.
        sensor.backgroundColor = NSColor(white: 0, alpha: 0.01)
        panel.ignoresMouseEvents = true

        let view = IslandView(model: model, store: store, ai: ai, chat: chat, media: NowPlayingService.shared,
                              onAction: { [weak self] url in self?.perform(url) },
                              onDismiss: { store.remove($0) },
                              onChat: { [weak self] in self?.openChat() })
        let hosting = FirstMouseHostingView(rootView: view)
        hosting.onEnter = { [weak self] in self?.cancelClose() }
        hosting.onExit = { [weak self] in self?.scheduleClose() }
        panel.contentView = hosting
        (panel as? KeyablePanel)?.activityKey = { [weak self] in self?.handleActivityKey($0) ?? false }
        trackIsland = { [weak hosting] in hosting?.trackingRect = $0 }

        let sensorView = SensorView()
        sensorView.onEnter = { [weak self] in self?.mouseEnteredIsland() }
        sensorView.onExit = { [weak self] in self?.pending?.cancel() }   // simple passage : on n'ouvre pas
        sensorView.onClick = { [weak self] in self?.openActivities() }
        sensorView.onRightClick = { [weak self] event, view in
            guard let menu = self?.contextMenu?() else { return }
            NSMenu.popUpContextMenu(menu, with: event, for: view)
        }
        sensor.contentView = sensorView

        store.onPeek = { [weak self] activity in self?.peek(activity) }
        store.$activities.sink { [weak self] _ in DispatchQueue.main.async { self?.refresh() } }.store(in: &cancellables)
        ai.$state.sink { [weak self] state in
            DispatchQueue.main.async {
                guard let self else { return }
                let showing = state != .idle
                guard showing != self.model.aiShowing else { return }
                withAnimation(Self.openAnimation) { self.model.aiShowing = showing }
                self.refresh()
            }
        }.store(in: &cancellables)
        chat.store = store
        NotificationCenter.default.addObserver(forName: .notchOpenChat, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.openChat() }
        }
        chat.$open.sink { [weak self] open in
            DispatchQueue.main.async { self?.chatChanged(open) }
        }.store(in: &cancellables)
        store.$visible.sink { [weak self] _ in DispatchQueue.main.async { self?.refresh() } }.store(in: &cancellables)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.place() }
        }
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        // Media: start the watcher; show the card and wings; run the audio tap only while playing.
        let media = NowPlayingService.shared
        media.$info.removeDuplicates { ($0?.playing, $0 == nil) == ($1?.playing, $1 == nil) }.sink { [weak self] info in
            DispatchQueue.main.async {
                guard let self else { return }
                withAnimation(Self.openAnimation) {
                    self.model.mediaCard = info != nil
                    self.model.mediaWings = info?.playing == true
                }
                self.refresh()
            }
        }.store(in: &cancellables)
        media.start()
        place()
    }

    // MARK: Ouverture et fermeture

    private func mouseEnteredIsland() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.openActivities()
        }
        pending = work
        // Petit délai : traverser l'encoche avec la souris ne doit pas ouvrir l'île.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
    }

    func setHidden(_ value: Bool) {
        isHidden = value
        if value {
            pending?.cancel()
            peekEnd?.cancel()
            closeActivities()
        }
        visibilityChanged()
    }

    func visibilityChanged() {
        if LockScreen.shared.locked {
            pending?.cancel()
            peekEnd?.cancel()
            closeActivities()
        }
        NowPlayingService.shared.setSuspended(isHidden || LockScreen.shared.locked)
        refresh()
    }

    private func peek(_ activity: Activity) {
        guard !interactive, !isHidden, !LockScreen.shared.locked else { return }
        if !store.agentRequests.isEmpty && !activity.isAgentRequest { return }
        if model.expanded, let current = model.peeking, activity.id != current.id,
           activity.priority < current.priority { return }
        withAnimation(Self.openAnimation) { model.peeking = activity }
        setExpanded(true)
        peekEnd?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.interactive else { return }
            self.setExpanded(false)
        }
        peekEnd = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: work)
    }

    private func setExpanded(_ value: Bool) {
        guard model.expanded != value else { refresh(); return }
        withAnimation(value ? Self.openAnimation : Self.closeAnimation) { model.expanded = value }
        refresh()
        if !value {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, !self.model.expanded else { return }
                self.model.peeking = nil
                self.refresh()
            }
        }
    }

    private func setInteractive(_ value: Bool) {
        interactive = value
        panel.ignoresMouseEvents = !value
        sensor.ignoresMouseEvents = value
    }

    private func cancelClose() {
        pendingClose?.cancel()
        pendingClose = nil
    }

    private func scheduleClose() {
        guard interactive, !keyboardOpen, !model.chatShowing, !model.aiShowing, pendingClose == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingClose = nil
            guard !self.islandRect().contains(NSEvent.mouseLocation) else { return }
            self.closeActivities()
        }
        pendingClose = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    func openActivities(keyboard: Bool = false) {
        guard !isHidden, !LockScreen.shared.locked, !chat.open, !model.aiShowing else { return }
        if keyboard && keyboardOpen { closeActivities(); return }
        pending?.cancel()
        peekEnd?.cancel()
        cancelClose()
        keyboardOpen = keyboard
        setInteractive(true)
        withAnimation(Self.openAnimation) { model.peeking = nil }
        setExpanded(true)
        if keyboard { panel.makeKey() }
    }

    func showDemo(firstLaunch: Bool = false) {
        if isHidden { setHidden(false) }
        var input = ActivityInput(title: L("Demo · review a change"))
        input.source = "demo"
        input.kind = "agent.question"
        input.status = .waiting
        input.priority = .low
        input.ttl = 90
        input.peek = firstLaunch
        input.subtitle = L("This sample shows how an agent asks for your attention.")
        input.actions = [ActivityAction(label: L("Mark reviewed"), url: "notch://dismiss?id=welcome-demo", style: "primary")]
        store.upsert(id: "welcome-demo", input)
        if !firstLaunch && !keyboardOpen { openActivities(keyboard: true) }
    }

    private func closeActivities() {
        cancelClose()
        if keyboardOpen { panel.resignKey() }
        keyboardOpen = false
        setInteractive(false)
        setExpanded(false)
    }

    private func handleActivityKey(_ event: NSEvent) -> Bool {
        guard keyboardOpen, !chat.open, !model.aiShowing else { return false }
        switch event.keyCode {
        case 53: closeActivities()
        case 36, 76:
            guard let url = store.agentRequests.first?.defaultURL ?? store.visible.first?.defaultURL else { return false }
            perform(url)
        default: return false
        }
        return true
    }

    // MARK: Conversation

    /// Ouvre la conversation (raccourci ⌃⌥Espace, bouton « Demander » ou menu) avec l'agent choisi ou le plus rapide.
    /// Opens the island for a few seconds without the mouse (scripts, demos: `notch open 8`).
    func present(for seconds: Double) {
        if isHidden { setHidden(false) }
        peekEnd?.cancel()
        model.peeking = nil
        setExpanded(true)
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.interactive else { return }
            self.setExpanded(false)
        }
        peekEnd = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func openChat(resume conversation: SavedConversation? = nil) {
        if isHidden { setHidden(false) }
        LatencyBench.shared.refreshIfNeeded()          // au plus toutes les 6 h, sur secteur seulement
        if let conversation { chat.resume(conversation) }
        else if !chat.open {
            let r = ai.resolved
            chat.start(agent: r.agent, model: r.model, auto: ai.auto)
        }
        peekEnd?.cancel()
        model.peeking = nil
        setInteractive(true)
        setExpanded(true)
        keyboardOpen = false
        cancelClose()
        panel.makeKey()                                 // saisie au clavier, sans activer l'application
    }

    private func chatChanged(_ open: Bool) {
        guard open != model.chatShowing else { return }
        withAnimation(open ? Self.openAnimation : Self.closeAnimation) { model.chatShowing = open }
        refresh()
        if !open {
            panel.resignKey()
            // Fermeture : l'île se replie si la souris n'est plus dessus.
            if !islandRect().insetBy(dx: -6, dy: -6).contains(NSEvent.mouseLocation) {
                closeActivities()
            }
        }
    }

    private func perform(_ url: URL) {
        Actions.open(url, store: store)
        closeActivities()
    }

    // MARK: Position

    /// Rectangle de l'île visible, en coordonnées écran (raccords concaves compris).
    private func islandRect() -> CGRect {
        let g = model.geometry
        let size = model.islandSize(visibleCount: store.visible.count, totalCount: store.activities.count)
        let width = size.width + model.topRadius * 2
        return CGRect(x: g.screenFrame.midX - width / 2, y: g.screenFrame.maxY - size.height, width: width, height: size.height)
    }

    /// Fenêtre fixe centrée sur l'encoche, assez grande pour l'île ouverte (5 lignes) et son ombre.
    private func place() {
        model.geometry = .current()
        let g = model.geometry
        let size = CGSize(width: IslandModel.expandedWidth + 80,
                          height: g.notch.height + CGFloat(IslandModel.maxRows) * IslandModel.rowHeight
                              + IslandModel.aiBarHeight + 70)
        panel.setFrame(CGRect(x: g.screenFrame.midX - size.width / 2, y: g.screenFrame.maxY - size.height,
                              width: size.width, height: size.height), display: true)
        refresh()
    }

    /// Capteur ajusté à l'île visible ; fenêtres masquées sur un écran sans encoche quand il n'y a rien à dire.
    private var trackIsland: ((CGRect) -> Void)?

    func refresh() {
        let rect = islandRect()
        if sensor.frame != rect { sensor.setFrame(rect, display: false) }
        let visible = !isHidden && !LockScreen.shared.locked && (model.expanded || model.geometry.hasNotch || !store.visible.isEmpty || model.mediaWings)
        let spectrum = visible && model.expanded && model.peeking == nil && !model.chatShowing && !model.aiShowing && model.mediaWings
        AudioSpectrum.shared.setVisible(spectrum && !Motion.reduced && !ProcessInfo.processInfo.isLowPowerModeEnabled)
        let tracking = rect.offsetBy(dx: -panel.frame.minX, dy: -panel.frame.minY)
        trackIsland?(interactive ? tracking : .zero)
        if visible {
            if !panel.isVisible { panel.orderFrontRegardless() }
            if !sensor.isVisible { sensor.orderFrontRegardless() }
            if interactive && !rect.contains(NSEvent.mouseLocation) { scheduleClose() }
        } else {
            if panel.isVisible { panel.orderOut(nil) }
            if sensor.isVisible { sensor.orderOut(nil) }
        }
    }
}

/// Capteur invisible : signale l'entrée et la sortie de la souris (zone de suivi, aucun calcul sinon).
final class SensorView: NSView {
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    var onClick: (() -> Void)?
    var onRightClick: ((NSEvent, NSView) -> Void)?
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(a)
        area = a
    }

    override func mouseEntered(with event: NSEvent) { onEnter?() }
    override func mouseExited(with event: NSEvent) { onExit?() }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func rightMouseDown(with event: NSEvent) { onRightClick?(event, self) }
}

/// Accepte le premier clic : la fenêtre n'est jamais active.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    private var islandTrackingArea: NSTrackingArea?
    var trackingRect: CGRect = .zero {
        didSet {
            guard oldValue != trackingRect else { return }
            if let islandTrackingArea { removeTrackingArea(islandTrackingArea) }
            islandTrackingArea = nil
            guard !trackingRect.isEmpty else { return }
            let rect = convert(trackingRect, from: nil)
            let area = NSTrackingArea(rect: rect, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
            addTrackingArea(area)
            islandTrackingArea = area
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { super.mouseEntered(with: event); onEnter?() }
    override func mouseExited(with event: NSEvent) { super.mouseExited(with: event); onExit?() }
}
