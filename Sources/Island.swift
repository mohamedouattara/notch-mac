import AppKit
import SwiftUI
import Combine
import Carbon

/// Forme de l'encoche : bord supérieur droit, raccords concaves en haut (comme l'encoche matérielle qui « coule »
/// dans le bord de l'écran) et arrondis continus en bas. Les deux rayons s'animent pendant l'ouverture.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat
    /// On a screen without a notch: the gap above the island, which then floats as a capsule (closed) or a rounded
    /// panel (open), like the iPhone's Dynamic Island. 0 keeps the shape of the notch.
    var floating: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        if floating > 0 {
            let body = CGRect(x: rect.minX + topRadius, y: rect.minY + floating,
                              width: max(0, rect.width - topRadius * 2), height: max(0, rect.height - floating))
            return RoundedRectangle(cornerRadius: min(bottomRadius, body.height / 2), style: .continuous).path(in: body)
        }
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

/// The screen Notch lives on. On a screen without a notch, Notch draws a pill at the top center of it.
enum IslandScreen: String, CaseIterable, Identifiable {
    /// The Mac's own screen, with its notch (the main screen when the lid is closed).
    case builtIn
    /// The screen with the menu bar, chosen in System Settings › Displays.
    case main
    /// The screen you are working on: Notch moves there when you switch to an app on another screen.
    case active

    static let key = "islandScreen"
    static var choice: IslandScreen { UserDefaults.standard.string(forKey: key).flatMap(IslandScreen.init) ?? .builtIn }
    var id: String { rawValue }

    var title: String {
        switch self { case .builtIn: L("Built-in"); case .main: L("Main"); case .active: L("Active") }
    }

    /// The screen of the pointer, where the user just switched app.
    static var pointerScreen: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
    }

    func screen() -> NSScreen {
        let notched = NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
        switch self {
        case .builtIn: return notched ?? NSScreen.screens[0]
        case .main: return NSScreen.screens[0]
        case .active: return IslandScreen.pointerScreen ?? notched ?? NSScreen.screens[0]
        }
    }
}

/// Dimensions de l'encoche (ou de la pastille dessinée sur un écran sans encoche).
struct NotchGeometry: Equatable {
    var screenFrame: CGRect
    var visibleFrame: CGRect
    var notch: CGSize
    var hasNotch: Bool
    /// Height of the content inside the closed island (without the gap above a floating one).
    var compactHeight: CGFloat { hasNotch ? notch.height : notch.height - Self.floatingGap }
    /// Gap between the top of a screen without a notch and the floating island.
    static let floatingGap: CGFloat = 4

    static func current() -> NotchGeometry {
        let screen = IslandScreen.choice.screen()
        let frame = screen.frame
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            return NotchGeometry(screenFrame: frame, visibleFrame: screen.visibleFrame,
                                 notch: CGSize(width: frame.width - left.width - right.width,
                                               height: screen.safeAreaInsets.top), hasNotch: true)
        }
        // A floating capsule a little taller than the menu bar, as the Dynamic Island in the iPhone's status bar.
        let menuBar = max(frame.maxY - screen.visibleFrame.maxY, 24)
        return NotchGeometry(screenFrame: frame, visibleFrame: screen.visibleFrame,
                             notch: CGSize(width: 110, height: NotchGeometry.floatingGap + 26), hasNotch: false)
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
    /// Clipboard card above the bar of the open island, when text was copied.
    static let clipboardHeight: CGFloat = 86
    @Published var clipboardCard = false
    /// The island opened by itself because text was just copied.
    @Published var clipboardPeek = false
    static let aiResultHeight: CGFloat = 280
    /// Wide enough for a 15 pt reading column, as in the Claude and ChatGPT apps.
    static let defaultChatSize = CGSize(width: 680, height: 600)
    private static let minimumChatWidth: CGFloat = expandedWidth
    static let panelSidePadding: CGFloat = 80
    private static let minimumChatHeight: CGFloat = 300
    @Published var chatSize = IslandModel.defaultChatSize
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

    var maximumChatSize: CGSize {
        let center = geometry.screenFrame.midX
        let halfWidth = min(center - geometry.visibleFrame.minX, geometry.visibleFrame.maxX - center)
        return CGSize(width: max(1, halfWidth * 2 - Self.panelSidePadding),
                      height: max(1, geometry.screenFrame.maxY - geometry.visibleFrame.minY - geometry.notch.height - 32))
    }

    func fittingChatSize(_ size: CGSize) -> CGSize {
        let limit = maximumChatSize
        return CGSize(width: min(max(Self.minimumChatWidth, size.width), limit.width),
                      height: min(max(Self.minimumChatHeight, size.height), limit.height))
    }

    /// Taille de l'île (hors raccords concaves). Repliée : ailes seulement s'il reste des notifications visibles ;
    /// ouverte : toutes les activités récentes (6 lignes au plus).
    /// Height of the box showing the whole text of a request (a permission's command): wrapped lines, 7 at most, then it scrolls.
    static func detailHeight(_ activity: Activity?) -> CGFloat {
        guard let text = activity?.detail, !text.isEmpty else { return 0 }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).reduce(0) { $0 + max(1, ($1.count + 57) / 58) }
        return CGFloat(min(lines, 7)) * 15 + 16 + 22      // text + padding + shortcut hint
    }

    func islandSize(visibleCount: Int, totalCount: Int, detailHeight: CGFloat = 0) -> CGSize {
        let g = geometry.notch
        if expanded {
            if clipboardPeek && !chatShowing && peeking == nil {
                return CGSize(width: IslandModel.expandedWidth, height: header + IslandModel.clipboardHeight + 22)
            }
            if chatShowing && peeking == nil {
                return CGSize(width: chatSize.width, height: header + chatSize.height)
            }
            if aiShowing && peeking == nil {
                return CGSize(width: IslandModel.expandedWidth, height: header + IslandModel.aiResultHeight + 14)
            }
            let media = peeking == nil && mediaCard
            let rows = peeking != nil ? 1 : (media && totalCount == 0 ? 0 : max(min(totalCount, Self.rowLimit(media: media)), 1))
            let bar = peeking != nil ? 0 : IslandModel.aiBarHeight + (clipboardCard ? IslandModel.clipboardHeight : 0)
            return CGSize(width: IslandModel.expandedWidth,
                          height: header + CGFloat(rows) * IslandModel.rowHeight + (media ? IslandModel.mediaCardHeight : 0) + bar + 18 + detailHeight)
        }
        // Without a notch and with nothing to show, Notch rests as a thin line at the top edge: it does not cover the
        // windows below (on a screen without a menu bar, a capsule would sit over their tabs and toolbars). Pushing
        // the pointer against that line opens it; an activity turns it back into a capsule.
        if resting { return IslandModel.restingSize }
        let wings = visibleCount == 0 && !mediaWings ? 0 : IslandModel.wing * 2
        return CGSize(width: g.width + wings, height: g.height)
    }
    var topRadius: CGFloat { expanded ? 16 : 7 }
    /// Top of the open island: the camera's band under a notch; without one, the gap above the floating panel, a
    /// margin, and a bottom margin that clears its large rounded corners.
    var header: CGFloat { geometry.hasNotch ? geometry.notch.height : NotchGeometry.floatingGap + 12 + floatingFooter }
    var floatingFooter: CGFloat { geometry.hasNotch ? 0 : 6 }
    static let restingSize = CGSize(width: 90, height: 7)
    /// Set by the island controller: closed on a screen without a notch, with no activity and no media.
    @Published var resting = false
}

enum ChatResize: Equatable {
    case drag(CGPoint), endDrag, adjust(CGSize), maximize, reset
}

/// The island animates within its panel. Chat resizing adjusts the panel on user events while keeping it anchored to the notch.
/// A small sensor and a tracking area handle pointer entry and exit.
@MainActor
final class IslandController {
    private let store: ActivityStore
    private let model = IslandModel()
    let ai = AISession()
    let chat = ChatSession()
    /// When the island last folded itself because the pointer left: it does not reopen in the next instant.
    private var lastAutoClose = Date.distantPast
    private lazy var chatWindow = ChatWindowController(chat: chat)
    /// Chat shown in the island (open and not detached in its own window).
    private var chatInIsland: Bool { chat.open && !chat.detached }
    var chatWindowIsKey: Bool { chat.detached && chatWindow.isKey }
    private let panel: NSPanel
    private let sensor: NSPanel
    private var cancellables: Set<AnyCancellable> = []
    private var interactive = false
    private var pending: DispatchWorkItem?
    private var peekEnd: DispatchWorkItem?
    private var pendingClose: DispatchWorkItem?
    private var activityRefreshPending = false
    private var keyboardOpen = false
    private static let chatSizeKey = "chatWindowSize"
    private static let legacyChatWidth: CGFloat = 470
    private var preferredChatSize = IslandModel.defaultChatSize
    private var resizeStart: (cursor: CGPoint, size: CGSize)?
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
        if let saved = UserDefaults.standard.array(forKey: Self.chatSizeKey) as? [Double], saved.count == 2,
           saved[0].isFinite, saved[1].isFinite, saved[0] > 0, saved[1] > 0 {
            preferredChatSize = CGSize(width: saved[0], height: saved[1])
            // Size saved by Notch ≤ 0.3 at the old 12.5 pt text: move to the new reading size once.
            if !UserDefaults.standard.bool(forKey: "chatReadingSizeMigrated") {
                UserDefaults.standard.set(true, forKey: "chatReadingSizeMigrated")
                if saved[0] <= Self.legacyChatWidth { preferredChatSize = IslandModel.defaultChatSize }
            }
        }

        let view = IslandView(model: model, store: store, ai: ai, chat: chat, media: NowPlayingService.shared,
                              onAction: { [weak self] url in self?.perform(url) },
                              onDismiss: { store.remove($0) },
                              onChat: { [weak self] in self?.openChat() },
                              onChatResize: { [weak self] in self?.resizeChat($0) },
                              onClipboardDone: { [weak self] in self?.clipboardUsed() })
        let hosting = FirstMouseHostingView(rootView: view)
        hosting.onEnter = { [weak self] in self?.cancelClose() }
        hosting.onExit = { [weak self] in self?.scheduleClose() }
        panel.contentView = hosting
        (panel as? KeyablePanel)?.handleKey = { [weak self] event in
            guard let self else { return false }
            return self.chatInIsland ? self.handleChatKey(event) : self.handleActivityKey(event)
        }
        (panel as? KeyablePanel)?.chatEditingKeys = { [weak self] in self?.chatInIsland == true }
        (panel as? KeyablePanel)?.pasteImage = { [weak self] in self?.pasteImageIntoChat() ?? false }
        chatWindow.pasteImage = { [weak self] in self?.pasteImageIntoChat() ?? false }
        chatWindow.handleKey = { [weak self] event in self?.handleChatKey(event) ?? false }
        trackIsland = { [weak hosting] in hosting?.trackingRect = $0 }

        let sensorView = SensorView()
        sensorView.onEnter = { [weak self] in self?.mouseEnteredIsland() }
        sensorView.onExit = { [weak self] in self?.pending?.cancel() }   // simple passage : on n'ouvre pas
        // A file dragged onto the notch opens the chat, which then takes the drop; a quick release lands here.
        sensorView.onDragEnter = { [weak self] in self?.openChat() }
        sensorView.onDrop = { [weak self] urls in
            guard let self else { return }
            self.openChat()
            self.chat.droppedFiles.append(contentsOf: urls)
        }
        sensorView.onClick = { [weak self] in
            guard let self else { return }
            if self.store.visible.isEmpty && self.store.agentRequests.isEmpty { self.openChat() }
            else { self.openActivities() }
        }
        sensorView.onRightClick = { [weak self] event, view in
            guard let menu = self?.contextMenu?() else { return }
            NSMenu.popUpContextMenu(menu, with: event, for: view)
        }
        sensor.contentView = sensorView

        store.onPeek = { [weak self] activity in self?.peek(activity) }
        store.objectWillChange.sink { [weak self] _ in self?.scheduleActivityRefresh() }.store(in: &cancellables)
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
        updateClipboardWatch()
        ScreenshotWatcher.shared.onScreenshot = { [weak self] url in
            guard let self else { return }
            ClipboardWatcher.shared.noteScreenshot(url)
            // In the chat, ⌘V will paste it; elsewhere, the island offers the image actions.
            if !self.chat.open, ClipboardOffer.enabled { self.showClipboardOffer() }
        }
        ScreenshotWatcher.shared.start()
        NotificationCenter.default.addObserver(forName: .notchCaptureScreen, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.captureScreen() }
        }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, (self.clipboardTimer != nil) != ClipboardOffer.enabled else { return }
                self.updateClipboardWatch()
            }
        }
        ClipboardWatcher.shared.$text.combineLatest(ClipboardWatcher.shared.$imageURL).dropFirst().sink { [weak self] text, image in
            DispatchQueue.main.async {
                let has = text != nil || image != nil
                guard let self, self.model.clipboardCard != has else { return }
                withAnimation(Self.openAnimation) { self.model.clipboardCard = has }
                self.refresh()
            }
        }.store(in: &cancellables)
        NotificationCenter.default.addObserver(forName: .notchOpenChat, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.openChat() }
        }
        chat.$open.combineLatest(chat.$detached).sink { [weak self] open, detached in
            DispatchQueue.main.async {
                guard let self else { return }
                self.chatChanged(open && !detached)
                if open && detached { self.chatWindow.show() } else { self.chatWindow.hide() }
                if open && !detached && !self.model.expanded { self.openChat() }
            }
        }.store(in: &cancellables)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.place() }
        }
        // "Active screen": Notch moves when you switch to an app on another screen (an event, not a pointer watch).
        // It stays put while open, and moves when it closes.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.followActiveScreen() }
        }
        UserDefaults.standard.publisher(for: \.islandScreen).dropFirst().removeDuplicates().sink { [weak self] _ in
            DispatchQueue.main.async { self?.place() }
        }.store(in: &cancellables)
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
            // Only if the pointer stayed on the notch, and not right after the island folded itself away.
            guard self.mouseOverIsland(margin: 4), Date().timeIntervalSince(self.lastAutoClose) > 0.4 else { return }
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

    /// ⌘V in the chat with an image in the clipboard (a screenshot made with ⌃⇧⌘4, an image copied from a page):
    /// the image is attached to the message. Text pastes as usual.
    func pasteImageIntoChat() -> Bool {
        let board = NSPasteboard.general
        guard chat.open else { return false }
        ClipboardWatcher.shared.refresh()
        // A screenshot saved by ⌘⇧4 after the last copy comes first; otherwise an image in the clipboard.
        if let shot = ClipboardWatcher.shared.recentScreenshot {
            chat.droppedFiles.append(shot)
            return true
        }
        guard board.string(forType: .string) == nil, let url = ClipboardWatcher.saveImage(from: board) else { return false }
        chat.droppedFiles.append(url)
        return true
    }

    // MARK: Assistant mode (push-to-talk)

    func startListening() {
        openChat()
        VoiceInput.shared.start()
    }

    func stopListening() {
        VoiceInput.shared.stop { [weak self] text in
            guard let self, !text.isEmpty else { return }
            self.chat.sendAsAssistant(text)
        }
    }

    // MARK: Screenshot into the chat

    /// ⌃⌥S or the composer button: Notch steps aside, you select an area or a window, and the picture is attached
    /// to the chat (opened if needed). Esc during the selection cancels, nothing changes.
    func captureScreen() {
        let detachedWindow = chat.open && chat.detached
        if detachedWindow { chatWindow.hide() }
        panel.orderOut(nil)
        ScreenCapture.capture { [weak self] url in
            guard let self else { return }
            self.panel.orderFrontRegardless()
            if let url {
                self.openChat()
                self.chat.droppedFiles.append(url)
            } else if detachedWindow {
                self.chatWindow.show()
            } else {
                self.refresh()
            }
        }
    }

    // MARK: Clipboard: a proposal when text is copied

    /// macOS has no notification for a copy: the change counter is read once a second (a single integer, with
    /// tolerance), only while the proposal is on.
    private var clipboardTimer: Timer?
    private var clipboardCount = NSPasteboard.general.changeCount
    private var clipboardEnd: DispatchWorkItem?

    func updateClipboardWatch() {
        clipboardTimer?.invalidate()
        clipboardTimer = nil
        guard ClipboardOffer.enabled else { return }
        clipboardCount = NSPasteboard.general.changeCount
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.clipboardTick() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        clipboardTimer = timer
    }

    private func clipboardTick() {
        guard !LockScreen.shared.locked, !isHidden else { return }   // nobody to offer it to
        let count = NSPasteboard.general.changeCount
        guard count != clipboardCount else { return }
        clipboardCount = count
        // Copies made in Notch itself (copy buttons, chat) are not offered back.
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        ClipboardWatcher.shared.refresh()
        guard ClipboardWatcher.shared.hasContent else { return }
        showClipboardOffer()
    }

    /// Bus (tests): behaves as if `text` had just been copied, without touching the clipboard.
    func simulateCopy(_ text: String) {
        guard ClipboardOffer.enabled else { return }
        ClipboardWatcher.shared.simulate(text)
        showClipboardOffer()
    }

    var islandState: [String: Any] {
        ["expanded": model.expanded, "clipboardOffer": model.clipboardPeek, "clipboardCard": model.clipboardCard,
         "aiShowing": model.aiShowing, "clipboardImage": ClipboardWatcher.shared.imageURL?.lastPathComponent ?? ""]
    }

    private func showClipboardOffer() {
        guard !isHidden, !LockScreen.shared.locked, !chat.open, !model.aiShowing, model.peeking == nil,
              !(interactive && model.expanded) else { return }
        withAnimation(Self.openAnimation) { model.clipboardPeek = true }
        setInteractive(true)
        setExpanded(true)
        scheduleClipboardEnd(after: ClipboardOffer.seconds)
    }

    /// Folds after the chosen time, unless the pointer is on it (then a little later).
    private func scheduleClipboardEnd(after seconds: Double) {
        clipboardEnd?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.model.clipboardPeek else { return }
            if self.mouseOverIsland(margin: 4) { return self.scheduleClipboardEnd(after: 2) }
            self.endClipboardOffer()
        }
        clipboardEnd = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// An action was chosen on the card: the island shows its result (or the chat), no longer folds on a timer.
    private func clipboardUsed() {
        clipboardEnd?.cancel()
        withAnimation(Self.openAnimation) { model.clipboardPeek = false }
        refresh()
    }

    func endClipboardOffer() {
        clipboardEnd?.cancel()
        guard model.clipboardPeek else { return }
        withAnimation(Self.closeAnimation) { model.clipboardPeek = false }
        if !model.aiShowing { closeActivities() }
    }

    private func peek(_ activity: Activity) {
        guard !interactive, !isHidden, !LockScreen.shared.locked else { return }
        // A chat open in the notch is never replaced by a preview (it used to vanish for 4.5 s, then the island
        // folded with it): the activity stays in the notch's list, and requests still show once the chat closes.
        if chat.open && !chat.detached { return }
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
        if value {
            // What was just copied: read once when the island opens.
            ClipboardWatcher.shared.refresh()
            model.clipboardCard = ClipboardWatcher.shared.hasContent
        }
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
        guard interactive, !keyboardOpen, !model.chatShowing, !model.aiShowing, !model.clipboardPeek, pendingClose == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingClose = nil
            guard !self.mouseOverIsland() else { return }
            self.lastAutoClose = Date()
            self.closeActivities()
        }
        pendingClose = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    func openActivities(keyboard: Bool = false) {
        guard !isHidden, !LockScreen.shared.locked, !chatInIsland, !model.aiShowing else { return }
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

    func revealAgentRequest(_ id: String) {
        guard let request = store.activity(id), request.isAgentRequest else { return }
        if chatInIsland || model.aiShowing {
            if let url = request.defaultURL { perform(url) }
        } else if !keyboardOpen {
            if isHidden { setHidden(false) }
            openActivities(keyboard: true)
        }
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
        // Folding ends a clipboard proposal too (it used to stay on, invisible, and block the next ones).
        clipboardEnd?.cancel()
        if model.clipboardPeek { model.clipboardPeek = false }
        if keyboardOpen { panel.resignKey() }
        keyboardOpen = false
        setInteractive(false)
        setExpanded(false)
    }

    private func handleActivityKey(_ event: NSEvent) -> Bool {
        guard keyboardOpen, !chatInIsland, !model.aiShowing else { return false }
        let command = event.modifierFlags.intersection([.command, .option, .shift, .control]) == .command
        // ⌘↩ allows and ⌘⌫ denies the pending request; the plain keys stay harmless (↩ opens the terminal).
        if command, event.keyCode == 36 || event.keyCode == 76 || event.keyCode == 51 {
            let allow = event.keyCode != 51
            guard let request = store.agentRequests.first,
                  let action = request.actions.first(where: { $0.url.hasPrefix("notch://permission") && $0.url.hasSuffix(allow ? "allow" : "deny") }),
                  let url = URL(string: action.url) else { return false }
            perform(url)
            return true
        }
        switch event.keyCode {
        case 53: closeActivities()
        case 36, 76:
            guard let url = store.agentRequests.first?.defaultURL ?? store.visible.first?.defaultURL else { return false }
            perform(url)
        default: return false
        }
        return true
    }

    private func handleChatKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if event.keyCode == UInt16(kVK_Escape), modifiers.isEmpty {
            chat.close()
            return true
        }
        guard modifiers == .command || modifiers == [.command, .shift] else { return false }
        // ⌘+ ⌘− ⌘0: text size, as in browsers and the Claude and ChatGPT apps (⌘= and ⇧⌘= count as ⌘+).
        switch Int(event.keyCode) {
        case kVK_ANSI_Equal, kVK_ANSI_KeypadPlus: ChatTypography.step(1); return true
        case kVK_ANSI_Minus, kVK_ANSI_KeypadMinus: ChatTypography.step(-1); return true
        case kVK_ANSI_0 where modifiers == .command: ChatTypography.reset(); return true
        default: break
        }
        // ⌘N new conversation, ⌘K home (search and history): the current conversation stays in history.
        if modifiers == .command, event.keyCode == UInt16(kVK_ANSI_N) || event.keyCode == UInt16(kVK_ANSI_K) {
            chat.newConversation()
            return true
        }
        let keys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3]
        guard let index = keys.firstIndex(of: Int(event.keyCode)) else { return false }
        chat.selectDepth(AnswerDepth.allCases[index])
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

    /// `fresh`: always a new conversation (menu "New conversation"); otherwise the last one comes back if recent.
    func openChat(resume conversation: SavedConversation? = nil, fresh: Bool = false) {
        if isHidden { setHidden(false) }
        if let conversation { chat.resume(conversation) }
        else if chat.open, fresh { chat.newConversation() }
        else if !chat.open, !fresh, let recent = chat.resumable { chat.resume(recent) }
        else if !chat.open {
            let r = ai.resolved
            chat.start(agent: r.agent, model: r.model, auto: ai.auto)
        }
        if chat.detached { chatWindow.show(); return }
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
            finishChatResize()
            panel.resignKey()
            // Fermeture : l'île se replie si la souris n'est plus dessus.
            if !mouseOverIsland(margin: 6) {
                closeActivities()
            }
        }
    }

    private func resizeChat(_ change: ChatResize) {
        if case .endDrag = change { finishChatResize(); return }
        guard chatInIsland, model.expanded else { return }
        let size: CGSize
        switch change {
        case .drag(let cursor):
            if resizeStart == nil { resizeStart = (cursor, model.chatSize) }
            guard let start = resizeStart else { return }
            size = CGSize(width: start.size.width + 2 * (cursor.x - start.cursor.x),
                          height: start.size.height + start.cursor.y - cursor.y)
        case .adjust(let offset):
            size = CGSize(width: model.chatSize.width + offset.width, height: model.chatSize.height + offset.height)
        case .maximize: size = model.maximumChatSize
        case .reset: size = IslandModel.defaultChatSize
        case .endDrag: return
        }
        let fitted = model.fittingChatSize(size)
        if model.chatSize != fitted {
            model.chatSize = fitted
            refresh()
        }
        if resizeStart == nil { saveChatSize(change == .reset ? size : fitted) }
    }

    private func finishChatResize() {
        guard let start = resizeStart else { return }
        resizeStart = nil
        if start.size != model.chatSize { saveChatSize(model.chatSize) }
    }

    private func saveChatSize(_ size: CGSize) {
        guard size != preferredChatSize else { return }
        preferredChatSize = size
        UserDefaults.standard.set([Double(size.width), Double(size.height)], forKey: Self.chatSizeKey)
    }

    private func perform(_ url: URL) {
        Actions.open(url, store: store)
        closeActivities()
    }

    // MARK: Position

    /// The request whose full text is displayed: the one being peeked, otherwise the pinned agent request.
    private var shownDetailActivity: Activity? {
        model.peeking.flatMap { store.activity($0.id) } ?? store.agentRequests.first
    }

    /// The mouse is over the island, its top edge included: pushed against the top of the screen, the pointer sits
    /// exactly on the island's upper limit, which `CGRect.contains` leaves out (it used to fold and reopen the island
    /// in a loop).
    private func mouseOverIsland(margin: CGFloat = 2) -> Bool {
        let p = NSEvent.mouseLocation
        let r = islandRect()
        return p.x >= r.minX - margin && p.x <= r.maxX + margin && p.y >= r.minY - margin && p.y <= r.maxY + margin
    }

    /// Rectangle de l'île visible, en coordonnées écran (raccords concaves compris).
    private func islandRect() -> CGRect {
        let g = model.geometry
        let size = model.islandSize(visibleCount: store.visible.count, totalCount: store.activities.count,
                                    detailHeight: IslandModel.detailHeight(shownDetailActivity))
        let width = size.width + model.topRadius * 2
        return CGRect(x: g.screenFrame.midX - width / 2, y: g.screenFrame.maxY - size.height, width: width, height: size.height)
    }

    private func followActiveScreen() {
        guard IslandScreen.choice == .active, !model.expanded,
              let screen = IslandScreen.pointerScreen, screen.frame != model.geometry.screenFrame else { return }
        place()
    }

    private func place() {
        model.geometry = .current()
        model.chatSize = model.fittingChatSize(preferredChatSize)
        refresh()
    }

    private func fitPanel() {
        let g = model.geometry
        let chatSize = model.chatShowing && model.expanded ? model.chatSize : .zero
        let width = min(g.screenFrame.width, max(IslandModel.expandedWidth, chatSize.width) + IslandModel.panelSidePadding)
        let activityHeight = CGFloat(IslandModel.maxRows) * IslandModel.rowHeight + IslandModel.aiBarHeight + 70
            + IslandModel.detailHeight(shownDetailActivity)
        let height = min(g.screenFrame.height, g.notch.height + max(activityHeight, chatSize.height + 32))
        let frame = CGRect(x: g.screenFrame.midX - width / 2, y: g.screenFrame.maxY - height,
                           width: width, height: height)
        if panel.frame != frame { panel.setFrame(frame, display: panel.isVisible) }
    }

    /// Capteur ajusté à l'île visible ; fenêtres masquées sur un écran sans encoche quand il n'y a rien à dire.
    private var trackIsland: ((CGRect) -> Void)?

    private func scheduleActivityRefresh() {
        guard !activityRefreshPending else { return }
        activityRefreshPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.activityRefreshPending = false
            self.refresh()
        }
    }

    func refresh() {
        let resting = !model.geometry.hasNotch && !model.expanded && store.visible.isEmpty && !model.mediaWings && model.peeking == nil
        if model.resting != resting { withAnimation(Self.openAnimation) { model.resting = resting } }
        fitPanel()
        let rect = islandRect()
        if sensor.frame != rect { sensor.setFrame(rect, display: false) }
        let visible = !isHidden && !LockScreen.shared.locked && (model.expanded || model.geometry.hasNotch || IslandScreen.choice != .builtIn || !store.visible.isEmpty || model.mediaWings)
        let spectrum = visible && model.expanded && model.peeking == nil && !model.chatShowing && !model.aiShowing && model.mediaWings
        AudioSpectrum.shared.setVisible(spectrum && !Motion.reduced && !ProcessInfo.processInfo.isLowPowerModeEnabled)
        let tracking = rect.offsetBy(dx: -panel.frame.minX, dy: -panel.frame.minY)
        trackIsland?(interactive ? tracking : .zero)
        if visible {
            if !panel.isVisible { panel.orderFrontRegardless() }
            if !sensor.isVisible { sensor.orderFrontRegardless() }
            if interactive && !mouseOverIsland() { scheduleClose() }
        } else {
            if panel.isVisible { panel.orderOut(nil) }
            if sensor.isVisible { sensor.orderOut(nil) }
        }
    }
}

/// Capteur invisible : signale l'entrée et la sortie de la souris (zone de suivi, aucun calcul sinon).
final class SensorView: NSView {
    var onDragEnter: (() -> Void)?
    var onDrop: (([URL]) -> Void)?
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

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        registerForDraggedTypes([.fileURL])
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDragEnter?()
        return .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else { return false }
        onDrop?(urls)
        return true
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

extension UserDefaults {
    @objc dynamic var islandScreen: String? { string(forKey: IslandScreen.key) }
}
