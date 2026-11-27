import SwiftUI
import AppKit

/// The chat detached from the notch: an ordinary window you can move, resize, put in full screen or beside
/// another app. Same conversation, same shortcuts; "Attach to the notch" puts it back in the island.
@MainActor
final class ChatWindowController: NSObject, NSWindowDelegate {
    private let chat: ChatSession
    private var window: KeyablePanel?
    /// Chat keys shared with the island (⌘N, ⌘1-3, ⌘+ ⌘− ⌘0, Esc).
    var handleKey: ((NSEvent) -> Bool)?
    private var hiding = false

    init(chat: ChatSession) {
        self.chat = chat
    }

    var isKey: Bool { window?.isKeyWindow == true && window?.isVisible == true }

    func show() {
        if window == nil {
            let w = KeyablePanel(contentRect: NSRect(x: 0, y: 0, width: 760, height: 780),
                                 styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                 backing: .buffered, defer: false)
            w.title = L("Notch chat")
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.hidesOnDeactivate = false
            w.isFloatingPanel = false
            w.becomesKeyOnlyIfNeeded = false
            w.collectionBehavior = [.fullScreenPrimary, .managed]
            w.minSize = NSSize(width: 440, height: 380)
            w.isMovableByWindowBackground = true
            w.contentView = NSHostingView(rootView: ChatWindowRoot(chat: chat, window: w))
            w.delegate = self
            w.handleKey = { [weak self] event in self?.handleKey?(event) ?? false }
            w.chatEditingKeys = { true }
            if !w.setFrameUsingName("NotchChatWindow") { w.center() }
            w.setFrameAutosaveName("NotchChatWindow")
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Hidden by Notch (chat closed or attached again): the conversation is not touched.
    func hide() {
        hiding = true
        window?.orderOut(nil)
        hiding = false
    }

    /// The window's close button closes the conversation, as Esc does (it stays in history unless ephemeral).
    func windowWillClose(_ notification: Notification) {
        if !hiding, chat.open { chat.close() }
    }
}

private struct ChatWindowRoot: View {
    @ObservedObject var chat: ChatSession
    weak var window: NSWindow?
    @AppStorage(IslandAppearance.key) private var appearance = IslandAppearance.system

    var body: some View {
        ChatView(chat: chat, onResize: { _ in }, detached: true)
            .padding(.top, 22)                       // room for the window buttons
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.islandBackground)
            .ignoresSafeArea()
            .onChange(of: appearance, initial: true) { _, value in
                window?.appearance = switch value {
                case .system: nil
                case .light: NSAppearance(named: .aqua)
                case .dark: NSAppearance(named: .darkAqua)
                }
            }
    }
}
