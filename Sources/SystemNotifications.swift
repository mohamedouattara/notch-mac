import AppKit
import SQLite3

/// Mirrors the notifications of your apps (Messages, Mail, Slack, Teams, Calendar…) in the island,
/// like the Dynamic Island: native app icon, title, text, and a tap that opens the app.
///
/// macOS has no public API to read other apps' notifications. Notch reads the Notification Center database
/// (`~/Library/Group Containers/group.com.apple.usernoted/db2/db`) in read-only mode, which requires
/// **Full Disk Access** for Notch (granted once in System Settings). Nothing leaves the Mac.
///
/// Energy: no polling. A file-system watch on the database journal wakes Notch only when macOS writes
/// a notification; Notch then reads the new rows only (by increasing id).
@MainActor
final class SystemNotifications {
    static let shared = SystemNotifications()
    static let enabledKey = "mirrorNotifications"
    private static let modesKey = "notificationAppModes"
    private static let previewsKey = "hideNotificationPreviews"
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.enabledKey)
            if newValue { start() } else { stop(); clearActivities() }
        }
    }

    enum Mode: String, CaseIterable {
        case ignore, quiet, peek

        var title: String {
            switch self {
            case .ignore: L("Ignore")
            case .quiet: L("Show quietly")
            case .peek: L("Open a preview")
            }
        }
    }

    private var modes = UserDefaults.standard.dictionary(forKey: modesKey) as? [String: String] ?? [:]

    var hidePreviews: Bool {
        get { UserDefaults.standard.bool(forKey: Self.previewsKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.previewsKey); clearActivities() }
    }

    func mode(for bundle: String) -> Mode { modes[bundle].flatMap(Mode.init(rawValue:)) ?? .quiet }

    func setMode(_ mode: Mode, for bundle: String) {
        modes[bundle] = mode == .quiet ? nil : mode.rawValue
        UserDefaults.standard.set(modes, forKey: Self.modesKey)
        if mode == .ignore { store?.remove("notif-" + bundle) }
    }

    func applications() -> [String] {
        var apps = Set(modes.keys)
        query("select distinct identifier from app") { row in
            if let id = sqlite3_column_text(row, 0) { apps.insert(String(cString: id)) }
        }
        return apps.subtracting(ignored).sorted { a, b in
            Self.appName(a).localizedStandardCompare(Self.appName(b)) == .orderedAscending
        }
    }

    /// Apps never mirrored (Notch itself, and system noise).
    private let ignored: Set<String> = ["com.mohamedouattara.Notch", "com.apple.ScreenTimeNotifications",
                                        "com.apple.controlcenter", "com.apple.UserNotificationCenter"]
    private weak var store: ActivityStore?
    private var sources: [DispatchSourceFileSystemObject] = []
    private var lastID: Int64 = -1
    private var pending: DispatchWorkItem?

    private static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/group.com.apple.usernoted/db2")
    }

    /// True when Notch can read the database (Full Disk Access granted).
    var accessible: Bool {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(Self.folder.appendingPathComponent("db").path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return false }
        return sqlite3_exec(db, "select 1 from record limit 1", nil, nil, nil) == SQLITE_OK
    }

    func attach(_ store: ActivityStore) {
        self.store = store
        start()
    }

    func start() {
        guard enabled, !LockScreen.shared.locked, sources.isEmpty, accessible else { return }
        lastID = maxID()
        for name in ["db", "db-wal"] {
            let fd = open(Self.folder.appendingPathComponent(name).path, O_EVTONLY)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend], queue: .main)
            source.setEventHandler { [weak self] in self?.scheduleRead() }
            source.setCancelHandler { close(fd) }
            source.resume()
            sources.append(source)
        }
    }

    func stop() {
        pending?.cancel()
        pending = nil
        sources.forEach { $0.cancel() }
        sources.removeAll()
    }

    private func clearActivities() {
        guard let store else { return }
        store.removeNotifications()
    }

    /// Several writes arrive together: coalesce them into one bounded read.
    private func scheduleRead() {
        guard pending == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.pending = nil
            self?.readNew()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func query(_ sql: String, _ bind: Int64? = nil, row: (OpaquePointer) -> Void) {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(Self.folder.appendingPathComponent("db").path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        if let bind { sqlite3_bind_int64(stmt, 1, bind) }
        while sqlite3_step(stmt) == SQLITE_ROW { row(stmt) }
    }

    private func maxID() -> Int64 {
        var id: Int64 = 0
        query("select coalesce(max(rec_id), 0) from record") { id = sqlite3_column_int64($0, 0) }
        return id
    }

    private func readNew() {
        guard let store, enabled, !LockScreen.shared.locked else { return }
        let limit = 200
        let redact = hidePreviews
        var count = 0
        var newest: [String: (Int64, ActivityInput)] = [:]
        query("select r.rec_id, a.identifier, r.data from record r join app a on a.app_id = r.app_id where r.rec_id > ? order by r.rec_id limit \(limit)", lastID) { row in
            count += 1
            let id = sqlite3_column_int64(row, 0)
            lastID = max(lastID, id)
            guard let idText = sqlite3_column_text(row, 1) else { return }
            let bundle = String(cString: idText)
            guard !ignored.contains(bundle), mode(for: bundle) != .ignore else { return }
            let name = Self.appName(bundle)
            var input = ActivityInput(title: name)
            if !redact {
                guard let blob = sqlite3_column_blob(row, 2) else { return }
                let data = Data(bytes: blob, count: Int(sqlite3_column_bytes(row, 2)))
                guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                      let req = plist["req"] as? [String: Any] else { return }
                input.title = (req["titl"] as? String) ?? name
                let detail = [req["subt"] as? String, req["body"] as? String].compactMap { $0 }.filter { !$0.isEmpty }
                input.subtitle = detail.isEmpty ? name : detail.joined(separator: " · ")
            }
            input.source = "notification"
            input.kind = "app.notification"
            input.app = bundle
            input.status = .info
            input.priority = .low
            input.actions = [ActivityAction(label: L("Open"), url: "notch://open-app?bundle=" + bundle, style: "primary")]
            newest[bundle] = (id, input)
        }
        let updates = newest.values.sorted { $0.0 < $1.0 }
        let previewID = updates.last { update in update.1.app.map { mode(for: $0) == .peek } ?? false }?.0
        for (id, var input) in updates {
            guard let bundle = input.app else { continue }
            input.peek = id == previewID
            store.upsert(id: "notif-" + bundle, input, newNotification: true)
        }
        if count == limit { scheduleRead() }
    }

    static func appName(_ bundle: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return bundle }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}
