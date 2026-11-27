import AppKit
import IOKit.hidsystem

/// Shows key-driven brightness changes for the built-in display. The listen-only tap subscribes
/// to system-defined events. The display is read once after a brightness key changes it.
@MainActor
final class BrightnessHUD {
    static let shared = BrightnessHUD()
    private static let enabledKey = "brightnessHUD"
    private static let privacyPane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private static let getBrightness: GetBrightness? = {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard let library = dlopen(path, RTLD_LAZY | RTLD_LOCAL),
              let symbol = dlsym(library, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(symbol, to: GetBrightness.self)
    }()

    private weak var store: ActivityStore?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var pending: DispatchWorkItem?
    private var lastLevel: Int?

    var enabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }
    var running: Bool { tap != nil }

    func attach(_ store: ActivityStore) {
        self.store = store
        refresh()
    }

    func toggle() {
        UserDefaults.standard.set(!enabled, forKey: Self.enabledKey)
        if enabled { connect() } else { stop() }
    }

    func connect() {
        guard enabled else { return }
        if !CGPreflightListenEventAccess(), !CGRequestListenEventAccess() {
            NSWorkspace.shared.open(Self.privacyPane)
            return
        }
        refresh()
    }

    func refresh() {
        guard enabled, !LockScreen.shared.locked, Self.getBrightness != nil, CGPreflightListenEventAccess() else {
            stop()
            return
        }
        guard tap == nil else { return }
        let mask = CGEventMask(1) << NSEvent.EventType.systemDefined.rawValue
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                          eventsOfInterest: mask, callback: { _, type, event, _ in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                DispatchQueue.main.async { BrightnessHUD.shared.reenableTap() }
            } else if let key = NSEvent(cgEvent: event), key.type == .systemDefined,
                      BrightnessHUD.isBrightnessKeyDown(subtype: key.subtype.rawValue, data: key.data1) {
                DispatchQueue.main.async { BrightnessHUD.shared.scheduleReading() }
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: nil),
              let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else { return }
        self.tap = tap
        self.source = source
        lastLevel = Self.currentLevel()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func stop() {
        pending?.cancel()
        pending = nil
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        source = nil
        lastLevel = nil
        if store?.activity("hud-brightness") != nil { store?.remove("hud-brightness") }
    }

    private func reenableTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    private func scheduleReading() {
        guard tap != nil, pending == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pending = nil
            guard let level = Self.currentLevel(), level != self.lastLevel else { return }
            self.lastLevel = level
            var input = ActivityInput(title: L("Brightness"))
            input.source = "hud"
            input.kind = "hud.brightness"
            input.status = .info
            input.icon = level < 50 ? "sun.min.fill" : "sun.max.fill"
            input.color = "yellow"
            input.subtitle = "\(level) %"
            input.progress = Double(level) / 100
            input.priority = .high
            input.ttl = 1.8
            self.store?.upsert(id: "hud-brightness", input)
        }
        pending = work
        // The system handles the key before we read the new value. Held keys share this one-shot read.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private static func currentLevel() -> Int? {
        for screen in NSScreen.screens {
            guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value,
                  CGDisplayIsBuiltin(id) != 0, let getBrightness else { continue }
            var brightness: Float = 0
            if getBrightness(id, &brightness) == 0, brightness.isFinite, (0...1).contains(brightness) {
                return Int((brightness * 100).rounded())
            }
        }
        return nil
    }

    nonisolated static func isBrightnessKeyDown(subtype: Int16, data: Int) -> Bool {
        guard subtype == 8, (data >> 8) & 0xff == Int(NSEvent.EventType.keyDown.rawValue) else { return false }
        let key = (data >> 16) & 0xffff
        return key == Int(NX_KEYTYPE_BRIGHTNESS_UP) || key == Int(NX_KEYTYPE_BRIGHTNESS_DOWN)
    }
}
