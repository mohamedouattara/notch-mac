import Foundation
import Combine

/// Bouton d'une activité : un libellé et un lien (`notch://…`, `sysmon://…`, `https://…`).
struct ActivityAction: Codable, Hashable {
    var label: String
    var url: String
    var style: String? = nil      // « primary » (bouton plein), « destructive », ou bouton neutre
}

enum ActivityStatus: String, Codable {
    case working, waiting, done, info, warning, error
}

enum ActivityPriority: Int, Codable, Comparable {
    case low = 0, normal = 1, high = 2, urgent = 3

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    /// Accepte « low/normal/high/urgent » ou 0…3.
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let n = try? c.decode(Int.self) { self = ActivityPriority(rawValue: min(max(n, 0), 3)) ?? .normal; return }
        switch (try? c.decode(String.self))?.lowercased() {
        case "low": self = .low
        case "high": self = .high
        case "urgent": self = .urgent
        default: self = .normal
        }
    }
}

/// Une « activité » à la façon des Live Activities : n'importe quel programme en publie une sur le bus.
struct Activity: Identifiable, Equatable {
    var id: String
    var source: String
    var title: String
    var subtitle: String?
    var status: ActivityStatus
    var icon: String?             // nom de SF Symbol imposé par le producteur
    var kind: String?             // type d'évènement (voir ActivityStyle.kinds)
    var color: String?            // couleur imposée (« teal », « pink »…)
    var app: String?              // identifiant de l'application dont on affiche l'icône native
    var priority: ActivityPriority
    var progress: Double?         // 0…1
    var actions: [ActivityAction]
    var since: Date               // début de l'état actuel
    var updated: Date
    var expires: Date?
    /// Full text behind the subtitle (the whole command of a permission request), shown unabridged when the island is open.
    var detail: String? = nil

    @MainActor var style: ActivityStyle { ActivityStyle.of(self) }

    var isAgentRequest: Bool {
        status == .waiting && ((kind ?? "").hasPrefix("agent.") || source == "claude-code" || source == "codex")
    }

    /// What a tap on the activity opens, as on the Dynamic Island: the terminal or link of the source if the
    /// producer gave one, otherwise the app that sent it.
    var defaultURL: URL? {
        let open = actions.first { a in
            guard let u = URL(string: a.url) else { return false }
            return u.scheme != "notch" || u.host == "focus" || u.host == "open-app" || u.host == "chat"
        }
        if let open { return URL(string: open.url) }
        return app.map { URL(string: "notch://open-app?bundle=" + $0) } ?? nil
    }

    /// Symbole de repli (ni icône imposée ni type connu), selon la source et l'état.
    var fallbackSymbol: String {
        switch source {
        case "claude-code": return "sparkles"
        case "codex": return "chevron.left.forwardslash.chevron.right"
        case "sysmon": return "bolt.fill"
        default:
            switch status {
            case .waiting: return "hand.raised.fill"
            case .done: return "checkmark"
            case .warning: return "exclamationmark.triangle.fill"
            case .error: return "xmark.octagon.fill"
            case .working: return "circle.dotted"
            case .info: return "info"
            }
        }
    }
}

/// Ce que reçoit le bus (`PUT /activities/{id}`). Tous les champs sauf le titre sont facultatifs.
struct ActivityInput: Decodable {
    var source: String?
    var title: String
    var subtitle: String?
    var status: ActivityStatus?
    var icon: String?
    var kind: String?
    var color: String?
    var app: String?              // identifiant d'application (com.anthropic.claudefordesktop…)
    var priority: ActivityPriority?
    var progress: Double?
    var ttl: Double?              // secondes avant disparition automatique
    var peek: Bool?               // déplier brièvement l'île à l'arrivée
    var actions: [ActivityAction]?
    var detail: String?           // texte complet (commande d'une demande d'autorisation)
}

/// Liste des activités, triée par importance. Aucune scrutation : une seule minuterie, armée pour la prochaine expiration.
@MainActor
final class ActivityStore: ObservableObject {
    private struct Snapshot: Equatable {
        var activities: [Activity] = []
        var visible: [Activity] = []
    }

    @Published private var snapshot = Snapshot()
    /// Toutes les activités récentes (consultables au survol de l'encoche).
    var activities: [Activity] { snapshot.activities }
    /// Activités encore affichées autour de l'encoche : les autres se sont « effacées » après la durée choisie.
    var visible: [Activity] { snapshot.visible }
    /// Appelé quand une activité demande à être montrée (nouvelle, ou changement d'état avec `peek`).
    var onPeek: ((Activity) -> Void)?
    private var expiryTimer: Timer?
    private(set) var latestIntegrationEvent: [String: (name: String, date: Date)] = [:]

    func noteIntegrationEvent(_ integration: String, name: String) {
        latestIntegrationEvent[integration] = (name, Date())
    }

    var agentRequests: [Activity] { activities.filter(\.isAgentRequest) }

    static let durationKey = "notificationDuration"        // secondes ; 0 = jamais
    static let keepActionsKey = "keepActionRequests"

    /// Durée d'affichage d'une notification autour de l'encoche (30 s par défaut ; 0 = toujours visible).
    var duration: TimeInterval {
        get { UserDefaults.standard.object(forKey: Self.durationKey) as? Double ?? 30 }
        set { UserDefaults.standard.set(newValue, forKey: Self.durationKey); refreshVisibility() }
    }
    /// Les demandes d'action (autorisation, question) restent affichées tant qu'elles ne sont pas traitées.
    var keepActionRequests: Bool {
        get { UserDefaults.standard.object(forKey: Self.keepActionsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.keepActionsKey); refreshVisibility() }
    }

    func upsert(id: String, _ input: ActivityInput, newNotification: Bool = false) {
        let now = Date()
        let previous = activities.first { $0.id == id }
        let status = input.status ?? previous?.status ?? .info
        let activity = Activity(
            id: id,
            source: input.source ?? previous?.source ?? "custom",
            title: input.title,
            subtitle: input.subtitle,
            status: status,
            icon: input.icon,
            kind: input.kind,
            color: input.color,
            app: input.app ?? previous?.app,
            priority: input.priority ?? previous?.priority ?? .normal,
            progress: input.progress,
            actions: input.actions ?? previous?.actions ?? [],
            since: previous?.status == status ? previous!.since : now,
            updated: now,
            expires: input.ttl.map { now.addingTimeInterval($0) },
            detail: input.detail)
        if activity.source == "sysmon" { noteIntegrationEvent("sysmon", name: activity.kind ?? "activity") }
        var updated = activities.filter { $0.id != id }
        updated.append(activity)
        updated.sort(by: Self.precedes)
        updateActivities(updated, now: now)
        let changed = previous == nil || previous?.status != status
        let attention = activity.isAgentRequest && activity.source != "demo"
        let newRequest = attention && (previous?.isAgentRequest != true || previous?.kind != activity.kind
                                        || (input.peek == true && previous?.subtitle != activity.subtitle))
        if changed || newRequest { LockScreen.shared.relay(activity) }
        if previous?.isAgentRequest == true, !attention { LockScreen.shared.dismissAgentRequest(id) }
        if (input.peek == true && (changed || newNotification)) || newRequest, !LockScreen.shared.locked {
            onPeek?(activity)
        }
    }

    func activity(_ id: String) -> Activity? { activities.first { $0.id == id } }

    func remove(_ id: String) {
        if activity(id)?.isAgentRequest == true { LockScreen.shared.dismissAgentRequest(id) }
        updateActivities(activities.filter { $0.id != id }, now: Date())
    }

    func removeNotifications() {
        updateActivities(activities.filter { $0.source != "notification" }, now: Date())
    }

    /// Recalcule les activités visibles et arme une seule minuterie pour le prochain changement
    /// (une activité qui s'efface ou qui expire). Aucune scrutation.
    func refreshVisibility() {
        updateActivities(activities, now: Date())
    }

    private func updateActivities(_ updated: [Activity], now: Date) {
        let duration = duration
        let keepActionRequests = keepActionRequests
        let active = updated.filter { ($0.expires ?? .distantFuture) > now }
        var next = active.lazy.compactMap(\.expires).min()
        let visible = active.filter { activity in
            guard duration > 0, !(keepActionRequests && activity.status == .waiting) else { return true }
            let quietAt = activity.updated.addingTimeInterval(duration)
            guard quietAt > now else { return false }
            next = min(next ?? quietAt, quietAt)
            return true
        }
        let updatedSnapshot = Snapshot(activities: active, visible: visible)
        if updatedSnapshot != snapshot { snapshot = updatedSnapshot }
        scheduleNext(at: next?.addingTimeInterval(0.1))
    }

    /// Attend votre action d'abord, puis par priorité, puis la plus récente.
    private static func precedes(_ a: Activity, _ b: Activity) -> Bool {
        if a.isAgentRequest != b.isAgentRequest { return a.isAgentRequest }
        let wa = a.status == .waiting, wb = b.status == .waiting
        if wa != wb { return wa }
        if a.priority != b.priority { return a.priority > b.priority }
        return a.updated > b.updated
    }

    private func scheduleNext(at date: Date?) {
        if let expiryTimer, expiryTimer.isValid, expiryTimer.fireDate == date { return }
        expiryTimer?.invalidate()
        expiryTimer = nil
        guard let date else { return }
        let t = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refreshVisibility() }
        }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        expiryTimer = t
    }
}
