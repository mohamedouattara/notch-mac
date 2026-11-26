import AppKit
import UserNotifications

/// Screen lock: third-party apps cannot draw on the macOS lock screen, so while the Mac is locked Notch
/// (1) sleeps — no audio tap, no media watcher, no rendering — and (2) turns important events into
/// standard macOS notifications, which the lock screen shows (agent waiting for you, answer ready, battery).
///
/// Lock and unlock are distributed notifications sent by macOS: no polling, no cost while nothing happens.
@MainActor
final class LockScreen: NSObject, UNUserNotificationCenterDelegate {
    static let shared = LockScreen()
    static let enabledKey = "lockScreenNotifications"
    static let attentionKey = "agentAttentionNotifications"
    private(set) var locked = false
    var onChange: (() -> Void)?
    var onOpenAgentRequest: ((String) -> Void)?
    private var observers: [NSObjectProtocol] = []
    private var lockScreenRequests: Set<String> = []

    var notificationsEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.enabledKey); if newValue { requestAuthorization() } }
    }

    var agentAttentionEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.attentionKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.attentionKey); if newValue { requestAuthorization() } }
    }

    func start() {
        UNUserNotificationCenter.current().delegate = self
        let center = DistributedNotificationCenter.default()
        observers.append(center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in
            Task { @MainActor in LockScreen.shared.setLocked(true) }
        })
        observers.append(center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in
            Task { @MainActor in LockScreen.shared.setLocked(false) }
        })
        if notificationsEnabled || agentAttentionEnabled { requestAuthorization() }
    }

    private func requestAuthorization() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }

    private func setLocked(_ value: Bool) {
        guard value != locked else { return }
        locked = value
        if value { SystemNotifications.shared.stop() } else { SystemNotifications.shared.start() }
        onChange?()
        if !value, !lockScreenRequests.isEmpty {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: Array(lockScreenRequests))
            lockScreenRequests.removeAll()
        }
    }

    /// Called for every activity that would pop out of the island. Only what deserves the lock screen goes through:
    /// an agent waiting for you, an error, a finished answer or debate, a power event. App notifications mirrored
    /// from Notification Center are skipped (macOS already shows them).
    func relay(_ activity: Activity) {
        guard activity.source != "notification", activity.source != "demo" else { return }
        let attention = activity.isAgentRequest
        if attention {
            guard locked ? notificationsEnabled : agentAttentionEnabled else { return }
        } else {
            guard locked, notificationsEnabled,
                  activity.status == .error || activity.status == .done || (activity.kind ?? "").hasPrefix("power.") else { return }
        }
        let content = UNMutableNotificationContent()
        content.title = attention ? L("An agent needs your attention") : activity.title
        if !SystemNotifications.shared.hidePreviews {
            let details = activity.subtitle ?? ""
            content.body = attention ? [activity.title, details].filter { !$0.isEmpty }.joined(separator: " · ") : details
        }
        content.threadIdentifier = activity.source
        if attention { content.sound = .default }
        let identifier = (attention ? "notch-attention-" : "notch-lock-") + activity.id
        if locked, !attention { lockScreenRequests.insert(identifier) }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil)) { error in
            if let error { NSLog("Notch notifications: %@", error.localizedDescription) }
        }
    }

    func dismissAgentRequest(_ id: String) {
        let center = UNUserNotificationCenter.current()
        let identifiers = ["notch-attention-" + id]
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                           withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                           withCompletionHandler completionHandler: @escaping () -> Void) {
        let prefix = "notch-attention-"
        let identifier = response.notification.request.identifier
        if identifier.hasPrefix(prefix), response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            let id = String(identifier.dropFirst(prefix.count))
            DispatchQueue.main.async { LockScreen.shared.onOpenAgentRequest?(id) }
        }
        completionHandler()
    }
}
