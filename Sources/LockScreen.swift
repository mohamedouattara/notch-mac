import AppKit
import UserNotifications

/// Screen lock: third-party apps cannot draw on the macOS lock screen, so while the Mac is locked Notch
/// (1) sleeps — no audio tap, no media watcher, no rendering — and (2) turns important events into
/// standard macOS notifications, which the lock screen shows (agent waiting for you, answer ready, battery).
///
/// Lock and unlock are distributed notifications sent by macOS: no polling, no cost while nothing happens.
@MainActor
final class LockScreen {
    static let shared = LockScreen()
    static let enabledKey = "lockScreenNotifications"
    private(set) var locked = false
    private var observers: [NSObjectProtocol] = []

    var notificationsEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.enabledKey); if newValue { requestAuthorization() } }
    }

    func start() {
        let center = DistributedNotificationCenter.default()
        observers.append(center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in
            Task { @MainActor in LockScreen.shared.setLocked(true) }
        })
        observers.append(center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in
            Task { @MainActor in LockScreen.shared.setLocked(false) }
        })
        if notificationsEnabled { requestAuthorization() }
    }

    private func requestAuthorization() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }

    private func setLocked(_ value: Bool) {
        guard value != locked else { return }
        locked = value
        if value {
            AudioSpectrum.shared.stop()
            NowPlayingService.shared.stop()
        } else {
            NowPlayingService.shared.start()   // the tap restarts when the watcher reports playback
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()   // seen on the lock screen: done
        }
    }

    /// Called for every activity that would pop out of the island. Only what deserves the lock screen goes through:
    /// an agent waiting for you, an error, a finished answer or debate, a power event. App notifications mirrored
    /// from Notification Center are skipped (macOS already shows them).
    func relay(_ activity: Activity) {
        guard locked, notificationsEnabled, activity.source != "notification" else { return }
        let important = activity.status == .waiting || activity.status == .error || activity.status == .done
            || (activity.kind ?? "").hasPrefix("power.")
        guard important else { return }
        let content = UNMutableNotificationContent()
        content.title = activity.title
        content.body = activity.subtitle ?? ""
        content.threadIdentifier = activity.source
        if activity.status == .waiting { content.sound = .default }
        let request = UNNotificationRequest(identifier: "notch-" + activity.id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
