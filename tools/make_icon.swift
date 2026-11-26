// Génère l'icône de Notch (grille macOS : forme à coins continus de 824 px sur 1024, ombre, dégradé).
// Usage : swift tools/make_icon.swift <dossier AppIcon.appiconset>
import AppKit

let out = CommandLine.arguments[1]
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let space = CGColorSpaceCreateDeviceRGB()
func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

/// Superellipse (n = 5) : approximation des coins continus des icônes Apple.
func squircle(_ r: CGRect, n: CGFloat = 5) -> CGPath {
    let p = CGMutablePath()
    let a = r.width / 2, b = r.height / 2, c = CGPoint(x: r.midX, y: r.midY)
    for i in 0...720 {
        let t = CGFloat(i) / 720 * 2 * .pi
        let x = pow(abs(cos(t)), 2 / n) * a * (cos(t) < 0 ? -1 : 1)
        let y = pow(abs(sin(t)), 2 / n) * b * (sin(t) < 0 ? -1 : 1)
        i == 0 ? p.move(to: CGPoint(x: c.x + x, y: c.y + y)) : p.addLine(to: CGPoint(x: c.x + x, y: c.y + y))
    }
    p.closeSubpath()
    return p
}

let body = CGRect(x: 100, y: 100, width: 824, height: 824)
// Même gabarit que l'icône de SysMon : arrondi de 185 px sur 824 (grille macOS).
let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Ombre portée
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: rgb(0x000000, 0.45))
ctx.addPath(shape); ctx.setFillColor(rgb(0x000000)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(shape); ctx.clip()
// Fond nocturne
let bg = CGGradient(colorsSpace: space, colors: [rgb(0x2F3557), rgb(0x161928), rgb(0x090A10)] as CFArray, locations: [0, 0.55, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
// Lueur venant du haut de l'écran
let glow = CGGradient(colorsSpace: space, colors: [rgb(0x7D8BFF, 0.55), rgb(0x7D8BFF, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 980), startRadius: 0, endCenter: CGPoint(x: 512, y: 980), endRadius: 560, options: [])
// Reflet discret en haut
let shine = CGGradient(colorsSpace: space, colors: [rgb(0xFFFFFF, 0.10), rgb(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(shine, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 700), options: [])

// L'île : capsule noire, halo coloré (orange → vert), liseré intérieur
let island = CGRect(x: 512 - 300, y: 470, width: 600, height: 176)
let capsule = CGPath(roundedRect: island, cornerWidth: 88, cornerHeight: 88, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 70, color: rgb(0xFF9F0A, 0.35))
ctx.addPath(capsule); ctx.setFillColor(rgb(0x000000)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: rgb(0x000000, 0.6))
ctx.addPath(capsule); ctx.setFillColor(rgb(0x000000)); ctx.fillPath()
ctx.restoreGState()
ctx.addPath(CGPath(roundedRect: island.insetBy(dx: 2, dy: 2), cornerWidth: 86, cornerHeight: 86, transform: nil))
ctx.setStrokeColor(rgb(0xFFFFFF, 0.10)); ctx.setLineWidth(3); ctx.strokePath()

// Symboles SF : étincelles d'un agent (orange système) et tâche terminée (vert système)
func symbol(_ name: String, _ colors: [NSColor], center: CGPoint, size: CGFloat) {
    let config = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
        .applying(NSImage.SymbolConfiguration(paletteColors: colors))
    guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
    let s = image.size
    image.draw(in: CGRect(x: center.x - s.width / 2, y: center.y - s.height / 2, width: s.width, height: s.height))
}
symbol("sparkles", [NSColor(red: 1.0, green: 0.62, blue: 0.04, alpha: 1)], center: CGPoint(x: island.minX + 118, y: island.midY), size: 92)
symbol("checkmark.circle.fill", [.white, NSColor(red: 0.19, green: 0.82, blue: 0.35, alpha: 1)], center: CGPoint(x: island.maxX - 118, y: island.midY), size: 92)
// Objectif de la caméra, au centre de l'île
ctx.addEllipse(in: CGRect(x: 512 - 22, y: island.midY - 22, width: 44, height: 44)); ctx.setFillColor(rgb(0x14182A)); ctx.fillPath()
ctx.addEllipse(in: CGRect(x: 512 - 9, y: island.midY - 2, width: 12, height: 12)); ctx.setFillColor(rgb(0x5468FF, 0.55)); ctx.fillPath()

// Deux lignes d'activité, sous l'île, à peine marquées
for (i, w) in [CGFloat(420), 300].enumerated() {
    let r = CGRect(x: 512 - w / 2, y: 380 - CGFloat(i) * 62, width: w, height: 26)
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: 13, cornerHeight: 13, transform: nil))
    ctx.setFillColor(rgb(0xFFFFFF, i == 0 ? 0.16 : 0.09)); ctx.fillPath()
}
ctx.restoreGState()
NSGraphicsContext.restoreGraphicsState()

let master = "\(out)/icon_1024.png"
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: master))
for size in [16, 32, 64, 128, 256, 512] {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
    p.arguments = ["-z", "\(size)", "\(size)", master, "--out", "\(out)/icon_\(size).png"]
    p.standardOutput = FileHandle.nullDevice; try! p.run(); p.waitUntilExit()
}
print("Icône générée dans \(out)")
