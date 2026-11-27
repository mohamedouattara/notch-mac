import AppKit
import ServiceManagement

/// Menu de Notch : icône dans la barre des menus et clic droit sur l'île.
/// Masquer l'île ne coupe pas le bus : les activités continuent d'arriver et s'afficheront au retour.
@MainActor
final class AppMenu: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let island: IslandController
    private var resumeTimer: Timer?

    private let store: ActivityStore

    init(island: IslandController, store: ActivityStore) {
        self.island = island
        self.store = store
        super.init()
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "capsule.portrait.inset.filled", accessibilityDescription: "Notch")
                ?? NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Notch")
            button.image?.isTemplate = true
            button.toolTip = "Notch"
        }
        statusItem.menu = makeMenu()
    }

    /// Menu reconstruit à chaque ouverture : les coches reflètent l'état réel.
    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        fill(menu)
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        fill(menu)
    }

    private func fill(_ menu: NSMenu) {
        if island.isHidden {
            menu.addItem(item(L("Show the notch"), #selector(showIsland), symbol: "eye"))
        } else {
            menu.addItem(item(L("Hide for 1 hour"), #selector(hideForAnHour), symbol: "eye.slash"))
            menu.addItem(item(L("Hide until reopened"), #selector(hideUntilShown), symbol: "eye.slash.circle"))
        }
        menu.addItem(.separator())

        let activities = item(L("Open activities"), #selector(openActivities), symbol: "bell.badge")
        activities.keyEquivalent = "a"
        activities.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(activities)
        menu.addItem(item(L("Try a demo activity"), #selector(tryDemo), symbol: "play.rectangle"))
        menu.addItem(item(L("Check integrations…"), #selector(checkIntegrations), symbol: "link"))

        // Conversation
        let chatItem = item(L("New conversation"), #selector(newChat), symbol: "bubble.left.and.text.bubble.right")
        chatItem.keyEquivalent = " "
        chatItem.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(chatItem)
        if !island.chat.saved.isEmpty {
            let history = NSMenuItem(title: L("Saved conversations"), action: nil, keyEquivalent: "")
            history.image = NSImage(systemSymbolName: "bookmark", accessibilityDescription: nil)
            let sub = NSMenu()
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = Locale(identifier: "fr_FR")
            for c in island.chat.saved.prefix(15) {
                let i = item("\(c.title) — \(formatter.localizedString(for: c.date, relativeTo: Date()))", #selector(resumeChat(_:)), symbol: nil)
                i.representedObject = c.id.uuidString
                sub.addItem(i)
            }
            sub.addItem(.separator())
            sub.addItem(item(L("Clear history…"), #selector(clearHistory), symbol: "trash"))
            history.submenu = sub
            menu.addItem(history)
        }
        menu.addItem(.separator())

        // Durée d'affichage des notifications autour de l'encoche (elles restent consultables au survol).
        let durations: [(String, Double)] = [("5 secondes", 5), ("10 secondes", 10), ("30 secondes", 30),
                                             ("1 minute", 60), ("5 minutes", 300), (L("Never"), 0)]
        let durationItem = NSMenuItem(title: L("Hide notifications after"), action: nil, keyEquivalent: "")
        durationItem.image = NSImage(systemSymbolName: "timer", accessibilityDescription: nil)
        let sub = NSMenu()
        for (title, value) in durations {
            let i = item(title, #selector(setDuration(_:)), symbol: nil)
            i.representedObject = value
            i.state = store.duration == value ? .on : .off
            sub.addItem(i)
        }
        sub.addItem(.separator())
        let keep = item(L("Keep action requests"), #selector(toggleKeepActions), symbol: nil)
        keep.state = store.keepActionRequests ? .on : .off
        keep.toolTip = L("A permission request or a question from an agent stays visible until you answer it.")
        sub.addItem(keep)
        durationItem.submenu = sub
        menu.addItem(durationItem)

        // Autorisations de Claude Code et actions IA
        let aiItem = NSMenuItem(title: "Intelligence", action: nil, keyEquivalent: "")
        aiItem.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        let aiMenu = NSMenu()
        let header = NSMenuItem(title: L("Claude Code permissions from the notch"), action: nil, keyEquivalent: "")
        header.isEnabled = false
        aiMenu.addItem(header)
        for (title, value) in [(L("Offer for 15 s"), 15.0), (L("Offer for 30 s"), 30.0), (L("Offer for 60 s"), 60.0), (L("Off"), 0.0)] {
            let i = item(title, #selector(setPermissionWindow(_:)), symbol: nil)
            i.representedObject = value
            i.state = ClaudeCodeAdapter.window == value ? .on : .off
            aiMenu.addItem(i)
        }
        aiMenu.addItem(.separator())
        let agentHeader = NSMenuItem(title: L("Default agent for quick actions"), action: nil, keyEquivalent: "")
        agentHeader.isEnabled = false
        aiMenu.addItem(agentHeader)
        let autoItem = item(L("Automatic — the fastest of the suitable models"), #selector(setDefaultAgent(_:)), symbol: "bolt.fill")
        autoItem.representedObject = "auto"
        autoItem.state = AIAgent.defaultIsAuto ? .on : .off
        aiMenu.addItem(autoItem)
        let f = LatencyBench.shared.fastest
        let measured = NSMenuItem(title: "   " + String(format: L("Fastest measured: %@"), "\(f.agent.title) · \(f.model.isEmpty ? L("default") : f.model)")
                                  + (f.seconds.map { String(format: " (%.1f s)", $0) } ?? " (" + L("not measured yet") + ")"), action: nil, keyEquivalent: "")
        measured.isEnabled = false
        aiMenu.addItem(measured)
        for agent in AIAgent.allCases {
            let i = item("\(agent.title) — \(agent.detail)", #selector(setDefaultAgent(_:)), symbol: nil)
            i.representedObject = agent.rawValue
            i.state = !AIAgent.defaultIsAuto && AIAgent.defaultAgent == agent ? .on : .off
            if let icon = agent == .api ? nil : AppIcons.icon(agent.appBundle) {
                let small = NSImage(size: NSSize(width: 16, height: 16))
                small.lockFocus(); icon.draw(in: NSRect(x: 0, y: 0, width: 16, height: 16)); small.unlockFocus()
                i.image = small
            }
            aiMenu.addItem(i)
        }
        aiMenu.addItem(.separator())
        // Un sous-menu de modèles par agent
        for agent in AIAgent.allCases {
            let m = NSMenuItem(title: String(format: L("%@ model"), agent.title), action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for model in agent.models {
                let i = item(model.title, #selector(setAgentModel(_:)), symbol: nil)
                i.representedObject = [agent.rawValue, model.id]
                i.state = agent.model == model.id ? .on : .off
                sub.addItem(i)
            }
            m.submenu = sub
            aiMenu.addItem(m)
        }
        aiMenu.addItem(.separator())
        let keyTitle = APIKeyStore.read() == nil ? L("Add Anthropic API key…") : L("Change Anthropic API key…")
        aiMenu.addItem(item(keyTitle, #selector(editAPIKey), symbol: "key"))
        aiMenu.addItem(item(L("Create a key on platform.claude.com…"), #selector(openConsole), symbol: "safari"))
        aiItem.submenu = aiMenu
        menu.addItem(aiItem)
        menu.addItem(.separator())
        // Dynamic Island: notifications of your apps, and the lock screen
        let notifItem = NSMenuItem(title: L("Notifications"), action: nil, keyEquivalent: "")
        notifItem.image = NSImage(systemSymbolName: "bell.badge", accessibilityDescription: nil)
        let notifMenu = NSMenu()
        let mirror = item(L("Show my apps' notifications in the notch"), #selector(toggleMirror), symbol: nil)
        mirror.state = SystemNotifications.shared.enabled && SystemNotifications.shared.accessible ? .on : .off
        notifMenu.addItem(mirror)
        if !SystemNotifications.shared.accessible {
            let grant = item(L("Allow Full Disk Access…"), #selector(openFullDiskAccess), symbol: "lock.open")
            grant.toolTip = L("macOS has no API to read other apps' notifications. Notch reads the Notification Center database, read-only, which needs Full Disk Access. Nothing leaves your Mac.")
            notifMenu.addItem(grant)
        }
        notifMenu.addItem(item(L("Notification settings by app"), #selector(configureNotificationApps), symbol: "slider.horizontal.3"))
        let redact = item(L("Hide notification previews"), #selector(toggleNotificationPreviews), symbol: "eye.slash")
        redact.state = SystemNotifications.shared.hidePreviews ? .on : .off
        notifMenu.addItem(redact)
        let attention = item(L("Banners when an agent needs attention"), #selector(toggleAgentAttention), symbol: "bell.badge")
        attention.state = LockScreen.shared.agentAttentionEnabled ? .on : .off
        notifMenu.addItem(attention)
        let lock = item(L("Important events on the lock screen"), #selector(toggleLockNotifications), symbol: nil)
        lock.state = LockScreen.shared.notificationsEnabled ? .on : .off
        lock.toolTip = L("While the Mac is locked, Notch sleeps and sends agent requests, finished answers and power events as macOS notifications.")
        notifMenu.addItem(lock)
        notifItem.submenu = notifMenu
        menu.addItem(notifItem)
        let mediaItem = NSMenuItem(title: L("Media"), action: nil, keyEquivalent: "")
        mediaItem.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: nil)
        let mediaMenu = NSMenu()
        let showMedia = item(L("Show now playing"), #selector(toggleMedia), symbol: nil)
        showMedia.state = NowPlayingService.shared.enabled ? .on : .off
        mediaMenu.addItem(showMedia)
        let spectrum = item(L("Live audio spectrum"), #selector(toggleSpectrum), symbol: nil)
        spectrum.state = AudioSpectrum.shared.enabled ? .on : .off
        spectrum.toolTip = L("Reads audio for the waveform only while the open player is playing. Nothing is recorded.")
        mediaMenu.addItem(spectrum)
        mediaMenu.addItem(.separator())
        let brightness = item(L("Brightness indicator"), #selector(toggleBrightnessHUD), symbol: "sun.max")
        brightness.state = BrightnessHUD.shared.enabled ? .on : .off
        brightness.toolTip = L("Show the built-in display brightness after a brightness key is pressed.")
        mediaMenu.addItem(brightness)
        if BrightnessHUD.shared.enabled && !BrightnessHUD.shared.running {
            mediaMenu.addItem(item(L("Connect brightness keys…"), #selector(connectBrightnessHUD), symbol: "lock.open"))
        }
        mediaItem.submenu = mediaMenu
        menu.addItem(mediaItem)
        let langItem = NSMenuItem(title: L("Language"), action: nil, keyEquivalent: "")
        langItem.image = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        let langMenu = NSMenu()
        for lang in AppLanguage.allCases {
            let i = item(lang.title, #selector(setLanguage(_:)), symbol: nil)
            i.representedObject = lang.rawValue
            i.state = AppLanguage.current == lang ? .on : .off
            langMenu.addItem(i)
        }
        langItem.submenu = langMenu
        menu.addItem(langItem)
        let login = item(L("Open at login"), #selector(toggleLogin), symbol: nil)
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        let quit = item(L("Quit Notch"), #selector(quit), symbol: nil)
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    private func item(_ title: String, _ action: Selector, symbol: String?) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        if let symbol { i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        return i
    }

    @objc private func setDuration(_ sender: NSMenuItem) {
        if let value = sender.representedObject as? Double { store.duration = value }
    }

    @objc private func setPermissionWindow(_ sender: NSMenuItem) {
        if let value = sender.representedObject as? Double { UserDefaults.standard.set(value, forKey: ClaudeCodeAdapter.windowKey) }
    }

    @objc private func setDefaultAgent(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String else { return }
        if raw == "auto" {
            UserDefaults.standard.set("auto", forKey: AIAgent.defaultKey)
            island.ai.auto = true
        } else if let agent = AIAgent(rawValue: raw) {
            AIAgent.defaultAgent = agent
            island.ai.auto = false
            island.ai.agent = agent
        }
    }

    @objc private func newChat() { island.openChat(fresh: true) }

    @objc private func openActivities() { island.openActivities(keyboard: true) }

    @objc private func tryDemo() { island.showDemo() }

    @objc private func checkIntegrations() { IntegrationGuide.show(store: store) }

    @objc private func resumeChat(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let c = island.chat.saved.first(where: { $0.id.uuidString == raw }) else { return }
        island.openChat(resume: c)
    }

    @objc private func clearHistory() {
        let alert = NSAlert()
        alert.messageText = L("Clear saved conversations?")
        alert.informativeText = L("Conversations and their agent sessions will be deleted.")
        alert.addButton(withTitle: L("Clear"))
        alert.addButton(withTitle: L("Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { island.chat.saved.forEach { c in
            island.chat.deleteSaved(c.id, footprint: ConversationFootprint.scan(c))   // Notch's copies and traces; files outside Notch stay
        }  }
    }

    @objc private func setAgentModel(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2, let agent = AIAgent(rawValue: pair[0]) else { return }
        agent.model = pair[1]
    }

    @objc private func editAPIKey() { APIKeyStore.prompt() }

    @objc private func openConsole() { NSWorkspace.shared.open(APIKeyStore.consoleURL) }

    @objc private func toggleKeepActions() { store.keepActionRequests.toggle() }

    @objc private func hideForAnHour() {
        island.setHidden(true)
        resumeTimer?.invalidate()
        resumeTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.showIsland() }
        }
    }

    @objc private func hideUntilShown() {
        resumeTimer?.invalidate()
        island.setHidden(true)
    }

    @objc func showIsland() {
        resumeTimer?.invalidate()
        island.setHidden(false)
    }

    @objc private func toggleLogin() {
        if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() }
        else { try? SMAppService.mainApp.register() }
    }

    /// Strings computed once at launch (event labels) follow the new language after a restart.
    @objc private func setLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String else { return }
        UserDefaults.standard.set(raw, forKey: "language")
    }

    @objc private func toggleMirror() {
        guard SystemNotifications.shared.accessible else { return openFullDiskAccess() }
        SystemNotifications.shared.enabled.toggle()
    }

    @objc private func toggleNotificationPreviews() { SystemNotifications.shared.hidePreviews.toggle() }

    @objc private func configureNotificationApps() {
        let service = SystemNotifications.shared
        guard service.accessible else { return openFullDiskAccess() }
        let alert = NSAlert()
        alert.messageText = L("Notification settings by app")
        let bundles = service.applications()
        alert.addButton(withTitle: L("Done"))
        if bundles.isEmpty {
            alert.informativeText = L("Apps appear here after macOS receives a notification from them.")
        } else {
            let rows = NSStackView()
            rows.orientation = .vertical
            rows.alignment = .leading
            rows.spacing = 8
            for bundle in bundles {
                let popup = NSPopUpButton()
                for mode in SystemNotifications.Mode.allCases { popup.addItem(withTitle: mode.title) }
                popup.selectItem(withTitle: service.mode(for: bundle).title)
                popup.target = self
                popup.action = #selector(setNotificationMode(_:))
                popup.identifier = NSUserInterfaceItemIdentifier(bundle)
                let label = NSTextField(labelWithString: SystemNotifications.appName(bundle))
                label.setContentHuggingPriority(.defaultLow, for: .horizontal)
                popup.setAccessibilityLabel(label.stringValue)
                rows.addArrangedSubview(NSStackView(views: [label, popup]))
                rows.arrangedSubviews.last?.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
            }
            let height = CGFloat(min(bundles.count, 8) * 32 + 8)
            let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 340, height: height))
            scroll.hasVerticalScroller = true
            scroll.drawsBackground = false
            scroll.documentView = rows
            rows.frame = NSRect(x: 0, y: 0, width: 322, height: rows.fittingSize.height)
            scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, rows.frame.height - height)))
            alert.accessoryView = scroll
        }
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func setNotificationMode(_ sender: NSPopUpButton) {
        guard let bundle = sender.identifier?.rawValue,
              SystemNotifications.Mode.allCases.indices.contains(sender.indexOfSelectedItem) else { return }
        SystemNotifications.shared.setMode(SystemNotifications.Mode.allCases[sender.indexOfSelectedItem], for: bundle)
    }

    @objc private func openFullDiskAccess() {
        NSWorkspace.shared.open(SystemNotifications.settingsURL)
    }

    @objc private func toggleLockNotifications() { LockScreen.shared.notificationsEnabled.toggle() }
    @objc private func toggleAgentAttention() { LockScreen.shared.agentAttentionEnabled.toggle() }

    @objc private func toggleMedia() { NowPlayingService.shared.enabled.toggle() }

    @objc private func toggleSpectrum() { AudioSpectrum.shared.enabled.toggle() }

    @objc private func toggleBrightnessHUD() { BrightnessHUD.shared.toggle() }

    @objc private func connectBrightnessHUD() { BrightnessHUD.shared.connect() }

    @objc func quit() { NSApp.terminate(nil) }
}
