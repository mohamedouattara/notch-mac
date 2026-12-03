import SwiftUI
import AppKit

/// The chat detached from the notch: an ordinary window you can move, resize, put in full screen or beside
/// another app. Same conversation, same shortcuts; "Attach to the notch" puts it back in the island.
@MainActor
final class ChatWindowController: NSObject, NSWindowDelegate {
    private let chat: ChatSession
    private var window: ChatAppWindow?
    /// Chat keys shared with the island (⌘N, ⌘1-3, ⌘+ ⌘− ⌘0, Esc).
    var handleKey: ((NSEvent) -> Bool)?
    var pasteImage: (() -> Bool)?
    private var hiding = false

    init(chat: ChatSession) {
        self.chat = chat
    }

    var isKey: Bool { window?.isKeyWindow == true && window?.isVisible == true }

    func show() {
        if window == nil {
            let w = ChatAppWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 780),
                                 styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                 backing: .buffered, defer: false)
            w.title = L("Notch chat")
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.hidesOnDeactivate = false
            w.tabbingMode = .disallowed
            // Opens on the desktop (Space) in use, not on the one where it was first created.
            w.collectionBehavior = [.fullScreenPrimary, .managed, .moveToActiveSpace]
            w.minSize = NSSize(width: 440, height: 380)
            // First click goes through: no click is spent activating the window.
            w.contentView = FirstMouseHostingView(rootView: ChatWindowRoot(chat: chat, window: w))
            w.delegate = self
            w.handleKey = { [weak self] event in self?.handleKey?(event) ?? false }
            w.pasteImage = { [weak self] in self?.pasteImage?() ?? false }
            if !w.setFrameUsingName("NotchChatWindow") { w.center() }
            w.setFrameAutosaveName("NotchChatWindow")
            Self.keepReachable(w)
            window = w
        }
        // While the chat has its window, Notch is a regular app: Dock icon (it can be kept in the Dock), ⌘Tab, menus.
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
            installMainMenu()
        }
        NSApp.activate(ignoringOtherApps: true)
        if let window { Self.keepReachable(window) }
        window?.makeKeyAndOrderFront(nil)
    }

    /// A saved size from another screen, or a window dragged past the top, can leave the title bar (and its close
    /// and minimize buttons) out of reach: the window is brought back inside the visible area of its screen.
    private static func keepReachable(_ w: NSWindow) {
        guard !w.styleMask.contains(.fullScreen),
              let visible = (w.screen ?? NSScreen.main)?.visibleFrame else { return }
        var f = w.frame
        f.size.width = min(f.width, visible.width)
        f.size.height = min(f.height, visible.height)
        f.origin.x = min(max(f.minX, visible.minX), visible.maxX - f.width)
        f.origin.y = min(max(f.minY, visible.minY), visible.maxY - f.height)
        if f != w.frame { w.setFrame(f, display: false) }
    }

    private func installMainMenu() {
        guard NSApp.mainMenu == nil || NSApp.mainMenu?.items.isEmpty == true else { return }
        let main = NSMenu()
        func submenu(_ title: String, _ items: [NSMenuItem]) {
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            holder.submenu = menu
            main.addItem(holder)
        }
        func item(_ title: String, _ action: Selector, _ key: String, _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = modifiers
            return i
        }
        submenu("Notch", [item(L("Hide Notch chat"), #selector(NSApplication.hide(_:)), "h"), .separator(),
                          item(L("Quit Notch"), #selector(NSApplication.terminate(_:)), "q")])
        submenu(L("Edit"), [item(L("Undo"), Selector(("undo:")), "z"), item(L("Redo"), Selector(("redo:")), "z", [.command, .shift]),
                            .separator(),
                            item(L("Cut"), #selector(NSText.cut(_:)), "x"), item(L("Copy"), #selector(NSText.copy(_:)), "c"),
                            item(L("Paste"), #selector(NSText.paste(_:)), "v"), item(L("Select All"), #selector(NSText.selectAll(_:)), "a")])
        submenu(L("Window"), [item(L("Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m"),
                              item(L("Zoom"), #selector(NSWindow.performZoom(_:)), ""),
                              item(L("Enter Full Screen"), #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
                              .separator(),
                              item(L("Close"), #selector(NSWindow.performClose(_:)), "w")])
        NSApp.mainMenu = main
    }

    /// Back to a notch-only app: no Dock icon once the chat window is gone.
    private func leaveRegularMode() {
        if NSApp.activationPolicy() == .regular { NSApp.setActivationPolicy(.accessory) }
    }

    /// Hidden by Notch (chat closed or attached again): the conversation is not touched.
    func hide() {
        hiding = true
        window?.orderOut(nil)
        hiding = false
        leaveRegularMode()
    }

    /// The window's close button closes the conversation, as Esc does (it stays in history unless ephemeral).
    func windowWillClose(_ notification: Notification) {
        if !hiding, chat.open { chat.close() }
        leaveRegularMode()
    }
}

private struct ChatWindowRoot: View {
    @ObservedObject var chat: ChatSession
    weak var window: NSWindow?
    @AppStorage(IslandAppearance.key) private var appearance = IslandAppearance.system

    var body: some View {
        // The content stays below the title bar (the safe area), so it never covers the close, minimize and zoom
        // buttons; in full screen the title bar goes and the content moves up by itself. Only the background fills
        // the whole window.
        ChatView(chat: chat, onResize: { _ in }, detached: true)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.islandBackground.ignoresSafeArea())
            .onChange(of: appearance, initial: true) { _, value in
                window?.appearance = switch value {
                case .system: nil
                case .light: NSAppearance(named: .aqua)
                case .dark: NSAppearance(named: .darkAqua)
                }
            }
    }
}
