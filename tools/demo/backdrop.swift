// Fond de scène pour les démonstrations : un dégradé façon fond d'écran macOS, au-dessus de la barre des menus
// et des fenêtres, mais sous l'île de Notch. Masque tout le contenu personnel de l'écran pendant l'enregistrement.
// Usage : swift backdrop.swift <secondes>
import AppKit

let seconds = Double(CommandLine.arguments.dropFirst().first ?? "20") ?? 20
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main!
let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2)   // Notch : +3
window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
window.ignoresMouseEvents = true

final class Gradient: NSView {
    override func draw(_ rect: NSRect) {
        NSGradient(colors: [NSColor(red: 0.16, green: 0.19, blue: 0.42, alpha: 1), NSColor(red: 0.42, green: 0.27, blue: 0.55, alpha: 1),
                            NSColor(red: 0.93, green: 0.55, blue: 0.42, alpha: 1)])?.draw(in: bounds, angle: -60)
        // Lueur douce sous l'encoche
        NSGradient(starting: NSColor.white.withAlphaComponent(0.18), ending: .clear)?
            .draw(fromCenter: NSPoint(x: bounds.midX, y: bounds.maxY), radius: 0,
                  toCenter: NSPoint(x: bounds.midX, y: bounds.maxY), radius: 520, options: [])
    }
}
window.contentView = Gradient()
window.orderFrontRegardless()
DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { exit(0) }
app.run()
