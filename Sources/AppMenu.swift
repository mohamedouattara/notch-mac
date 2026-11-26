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
            menu.addItem(item("Afficher l'encoche", #selector(showIsland), symbol: "eye"))
        } else {
            menu.addItem(item("Masquer pendant 1 heure", #selector(hideForAnHour), symbol: "eye.slash"))
            menu.addItem(item("Masquer jusqu'à réouverture", #selector(hideUntilShown), symbol: "eye.slash.circle"))
        }
        menu.addItem(.separator())

        // Conversation
        let chatItem = item("Nouvelle conversation", #selector(newChat), symbol: "bubble.left.and.text.bubble.right")
        chatItem.keyEquivalent = " "
        chatItem.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(chatItem)
        if !island.chat.saved.isEmpty {
            let history = NSMenuItem(title: "Conversations gardées", action: nil, keyEquivalent: "")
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
            sub.addItem(item("Effacer l'historique…", #selector(clearHistory), symbol: "trash"))
            history.submenu = sub
            menu.addItem(history)
        }
        menu.addItem(.separator())

        // Durée d'affichage des notifications autour de l'encoche (elles restent consultables au survol).
        let durations: [(String, Double)] = [("5 secondes", 5), ("10 secondes", 10), ("30 secondes", 30),
                                             ("1 minute", 60), ("5 minutes", 300), ("Jamais", 0)]
        let durationItem = NSMenuItem(title: "Masquer les notifications après", action: nil, keyEquivalent: "")
        durationItem.image = NSImage(systemSymbolName: "timer", accessibilityDescription: nil)
        let sub = NSMenu()
        for (title, value) in durations {
            let i = item(title, #selector(setDuration(_:)), symbol: nil)
            i.representedObject = value
            i.state = store.duration == value ? .on : .off
            sub.addItem(i)
        }
        sub.addItem(.separator())
        let keep = item("Garder les demandes d'action", #selector(toggleKeepActions), symbol: nil)
        keep.state = store.keepActionRequests ? .on : .off
        keep.toolTip = "Une autorisation ou une question d'un agent reste affichée jusqu'à ce que vous y répondiez."
        sub.addItem(keep)
        durationItem.submenu = sub
        menu.addItem(durationItem)

        // Autorisations de Claude Code et actions IA
        let aiItem = NSMenuItem(title: "Intelligence", action: nil, keyEquivalent: "")
        aiItem.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        let aiMenu = NSMenu()
        let header = NSMenuItem(title: "Autorisations de Claude Code depuis l'encoche", action: nil, keyEquivalent: "")
        header.isEnabled = false
        aiMenu.addItem(header)
        for (title, value) in [("Proposer pendant 15 s", 15.0), ("Proposer pendant 30 s", 30.0), ("Proposer pendant 60 s", 60.0), ("Désactivé", 0.0)] {
            let i = item(title, #selector(setPermissionWindow(_:)), symbol: nil)
            i.representedObject = value
            i.state = ClaudeCodeAdapter.window == value ? .on : .off
            aiMenu.addItem(i)
        }
        aiMenu.addItem(.separator())
        let agentHeader = NSMenuItem(title: "Agent par défaut des actions rapides", action: nil, keyEquivalent: "")
        agentHeader.isEnabled = false
        aiMenu.addItem(agentHeader)
        let autoItem = item("Automatique — le plus rapide parmi les modèles adaptés", #selector(setDefaultAgent(_:)), symbol: "bolt.fill")
        autoItem.representedObject = "auto"
        autoItem.state = AIAgent.defaultIsAuto ? .on : .off
        aiMenu.addItem(autoItem)
        let f = LatencyBench.shared.fastest
        let measured = NSMenuItem(title: "   Plus rapide mesuré : \(f.agent.title) · \(f.model.isEmpty ? "par défaut" : f.model)"
                                  + (f.seconds.map { String(format: " (%.1f s)", $0) } ?? " (pas encore mesuré)"), action: nil, keyEquivalent: "")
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
            let m = NSMenuItem(title: "Modèle \(agent.title)", action: nil, keyEquivalent: "")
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
        let keyTitle = APIKeyStore.read() == nil ? "Ajouter la clé API Anthropic…" : "Modifier la clé API Anthropic…"
        aiMenu.addItem(item(keyTitle, #selector(editAPIKey), symbol: "key"))
        aiMenu.addItem(item("Créer une clé sur platform.claude.com…", #selector(openConsole), symbol: "safari"))
        aiItem.submenu = aiMenu
        menu.addItem(aiItem)
        menu.addItem(.separator())
        let login = item("Ouvrir à la connexion", #selector(toggleLogin), symbol: nil)
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        let quit = item("Quitter Notch", #selector(quit), symbol: nil)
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

    @objc private func newChat() { island.openChat() }

    @objc private func resumeChat(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let c = island.chat.saved.first(where: { $0.id.uuidString == raw }) else { return }
        island.openChat(resume: c)
    }

    @objc private func clearHistory() {
        let alert = NSAlert()
        alert.messageText = "Effacer les conversations gardées ?"
        alert.informativeText = "Les conversations et leurs sessions d'agent seront supprimées."
        alert.addButton(withTitle: "Effacer")
        alert.addButton(withTitle: "Annuler")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { island.chat.saved.map(\.id).forEach(island.chat.deleteSaved) }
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

    @objc func quit() { NSApp.terminate(nil) }
}
