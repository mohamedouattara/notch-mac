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
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.enabledKey); newValue ? start() : stop() }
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
        guard enabled, sources.isEmpty, accessible else { return }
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
        sources.forEach { $0.cancel() }
        sources.removeAll()
    }

    /// Several writes arrive together: one read 0.3 s after the last one.
    private func scheduleRead() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.readNew() }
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
        guard let store else { return }
        var found: [(Int64, String, Data)] = []
        query("select r.rec_id, a.identifier, r.data from record r join app a on a.app_id = r.app_id where r.rec_id > ? order by r.rec_id limit 20", lastID) { s in
            guard let idText = sqlite3_column_text(s, 1), let blob = sqlite3_column_blob(s, 2) else { return }
            found.append((sqlite3_column_int64(s, 0), String(cString: idText),
                          Data(bytes: blob, count: Int(sqlite3_column_bytes(s, 2)))))
        }
        for (id, bundle, data) in found {
            lastID = max(lastID, id)
            guard !ignored.contains(bundle),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let req = plist["req"] as? [String: Any] else { continue }
            let title = (req["titl"] as? String) ?? Self.appName(bundle)
            let detail = [req["subt"] as? String, req["body"] as? String].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            var input = ActivityInput(title: title)
            input.source = "notification"
            input.subtitle = detail.isEmpty ? Self.appName(bundle) : detail
            input.kind = "app.notification"
            input.app = bundle
            input.status = .info
            input.peek = true
            input.actions = [ActivityAction(label: L("Open"), url: "notch://open-app?bundle=" + bundle, style: "primary")]
            // One entry per app, the latest replacing the previous, as notifications stack on iPhone.
            store.upsert(id: "notif-" + bundle, input)
        }
    }

    static func appName(_ bundle: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return bundle }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}
