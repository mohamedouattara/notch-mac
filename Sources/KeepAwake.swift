import Foundation
import IOKit.ps
import IOKit.pwr_mgt

/// "Keep the screen on while an answer runs": a macOS power assertion (the one video players and Keynote use), taken
/// when the chat starts working and released as soon as it stops. Nothing runs in between: macOS keeps the display
/// awake while the assertion exists, and drops it by itself if Notch quits.
///
/// With "Only on power adapter", the assertion is held only while the Mac is plugged in; a plug or unplug during an
/// answer is followed through a power-source notification, registered only while the chat works.
@MainActor
enum KeepAwake {
    static let enabledKey = "keepScreenOnWhileWorking"
    static let powerOnlyKey = "keepScreenOnPowerOnly"

    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
    /// On by default: an answer can be long, and the battery matters more than the screen.
    static var powerOnly: Bool { UserDefaults.standard.object(forKey: powerOnlyKey) as? Bool ?? true }

    private static var working = false
    private static var assertion: IOPMAssertionID = 0
    private static var held = false
    private static var powerSource: CFRunLoopSource?

    /// The chat started or stopped working.
    static func chatWorking(_ on: Bool) {
        working = on
        refresh()
    }

    /// Applies the current settings and state (also called when a setting changes).
    static func refresh() {
        let wanted = enabled && working
        watchPower(wanted && powerOnly)
        let hold = wanted && (!powerOnly || onPowerAdapter)
        if hold, !held {
            held = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                               IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                               "Notch: an answer is in progress" as CFString, &assertion) == kIOReturnSuccess
        } else if !hold, held {
            IOPMAssertionRelease(assertion)
            held = false
        }
    }

    private static var onPowerAdapter: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return true }
        return (type as String) == kIOPMACPowerKey
    }

    private static func watchPower(_ on: Bool) {
        if on, powerSource == nil {
            powerSource = IOPSNotificationCreateRunLoopSource({ _ in
                DispatchQueue.main.async { KeepAwake.refresh() }
            }, nil)?.takeRetainedValue()
            if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .defaultMode) }
        } else if !on, let source = powerSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
            powerSource = nil
        }
    }
}
