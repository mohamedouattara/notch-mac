import Foundation
import SQLite3

/// Notch's database (`~/Library/Application Support/Notch/notch.sqlite`): conversations and their messages,
/// pins and glossaries. SQLite comes with macOS: no dependency.
///
/// - Writes are incremental: after an answer, only the messages that changed are written (the JSON history was
///   rewritten whole each time).
/// - A full-text index (FTS5, accents ignored) finds a word in every conversation at once, and gives the agent
///   passages of past conversations related to a new question.
/// - On first launch, the JSON files are imported, then kept aside as `.migrated` backups.
/// Settings stay in UserDefaults; images and visuals stay files.
@MainActor
final class NotchStore {
    static let shared = NotchStore()

    private var db: OpaquePointer?
    /// What was last written, to write only what changed.
    private var metaHashes: [String: Int] = [:]
    private var messagesHashes: [String: Int] = [:]
    private var messageHashes: [String: Int] = [:]

    private static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Notch", isDirectory: true)
    }
    static var file: URL { folder.appendingPathComponent("notch.sqlite") }

    private init() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        guard sqlite3_open_v2(Self.file.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            db = nil
            return
        }
        exec("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;")
        exec("""
        CREATE TABLE IF NOT EXISTS conversations(id TEXT PRIMARY KEY, position INTEGER NOT NULL, meta BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS messages(rowid INTEGER PRIMARY KEY, id TEXT NOT NULL, conversation TEXT NOT NULL,
            position INTEGER NOT NULL, text TEXT NOT NULL, data BLOB NOT NULL, UNIQUE(conversation, id));
        CREATE INDEX IF NOT EXISTS messages_by_conversation ON messages(conversation, position);
        CREATE VIRTUAL TABLE IF NOT EXISTS messages_fts USING fts5(text, content='messages', content_rowid='rowid',
            tokenize='unicode61 remove_diacritics 2');
        CREATE TRIGGER IF NOT EXISTS messages_ai AFTER INSERT ON messages BEGIN
            INSERT INTO messages_fts(rowid, text) VALUES (new.rowid, new.text); END;
        CREATE TRIGGER IF NOT EXISTS messages_ad AFTER DELETE ON messages BEGIN
            INSERT INTO messages_fts(messages_fts, rowid, text) VALUES('delete', old.rowid, old.text); END;
        CREATE TRIGGER IF NOT EXISTS messages_au AFTER UPDATE OF text ON messages BEGIN
            INSERT INTO messages_fts(messages_fts, rowid, text) VALUES('delete', old.rowid, old.text);
            INSERT INTO messages_fts(rowid, text) VALUES (new.rowid, new.text); END;
        CREATE TABLE IF NOT EXISTS pins(id TEXT PRIMARY KEY, conversation TEXT NOT NULL, position INTEGER NOT NULL, data BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS knowledge(conversation TEXT PRIMARY KEY, data BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY, value TEXT);
        """)
        migrateIfNeeded()
    }

    var available: Bool { db != nil }

    // MARK: Conversations

    func loadConversations() -> [SavedConversation] {
        var messages: [String: [ChatMessage]] = [:]
        query("SELECT conversation, data FROM messages ORDER BY conversation, position") { row in
            guard let data = row.data(1), let m = try? JSONDecoder().decode(ChatMessage.self, from: data) else { return }
            messages[row.text(0), default: []].append(m)
        }
        var list: [SavedConversation] = []
        query("SELECT id, meta FROM conversations ORDER BY position") { row in
            guard let data = row.data(1), var c = try? JSONDecoder().decode(SavedConversation.self, from: data) else { return }
            c.messages = messages[row.text(0)] ?? []
            list.append(c)
        }
        // What was read is what is on disk: the next sync writes only the changes.
        for c in list { remember(c) }
        return list
    }

    /// Writes the history as it is now: changed conversations and messages only, deletions included.
    func sync(_ conversations: [SavedConversation]) {
        guard db != nil else { return }
        let encoder = JSONEncoder()
        exec("BEGIN")
        var kept = Set<String>()
        for (position, c) in conversations.enumerated() {
            let id = c.id.uuidString
            kept.insert(id)
            var meta = c
            meta.messages = []
            if let data = try? encoder.encode(meta) {
                let hash = data.hashValue ^ position
                if metaHashes[id] != hash {
                    run("INSERT OR REPLACE INTO conversations(id, position, meta) VALUES(?, ?, ?)", .text(id), .int(position), .blob(data))
                    metaHashes[id] = hash
                }
            }
            guard let all = try? encoder.encode(c.messages), messagesHashes[id] != all.hashValue else { continue }
            messagesHashes[id] = all.hashValue
            var ids = Set<String>()
            for (i, m) in c.messages.enumerated() {
                let mid = m.id.uuidString
                ids.insert(mid)
                guard let data = try? encoder.encode(m) else { continue }
                let key = id + mid, hash = data.hashValue ^ i
                if messageHashes[key] == hash { continue }
                run("""
                    INSERT INTO messages(id, conversation, position, text, data) VALUES(?, ?, ?, ?, ?)
                    ON CONFLICT(conversation, id) DO UPDATE SET position = excluded.position, text = excluded.text, data = excluded.data
                    """, .text(mid), .text(id), .int(i), .text(m.text), .blob(data))
                messageHashes[key] = hash
            }
            // Messages removed from the conversation (an answer regenerated, a cleanup).
            var gone: [String] = []
            query("SELECT id FROM messages WHERE conversation = ?", .text(id)) { row in
                if !ids.contains(row.text(0)) { gone.append(row.text(0)) }
            }
            for mid in gone {
                run("DELETE FROM messages WHERE conversation = ? AND id = ?", .text(id), .text(mid))
                messageHashes[id + mid] = nil
            }
        }
        for id in metaHashes.keys where !kept.contains(id) { delete(id) }
        exec("COMMIT")
    }

    private func delete(_ id: String) {
        run("DELETE FROM conversations WHERE id = ?", .text(id))
        run("DELETE FROM messages WHERE conversation = ?", .text(id))
        metaHashes[id] = nil
        messagesHashes[id] = nil
        messageHashes = messageHashes.filter { !$0.key.hasPrefix(id) }
    }

    private func remember(_ c: SavedConversation) {
        let encoder = JSONEncoder(), id = c.id.uuidString
        var meta = c
        meta.messages = []
        // Positions are rewritten on the first sync (cheap); messages are compared one by one.
        if let all = try? encoder.encode(c.messages) { messagesHashes[id] = all.hashValue }
        for (i, m) in c.messages.enumerated() {
            if let data = try? encoder.encode(m) { messageHashes[id + m.id.uuidString] = data.hashValue ^ i }
        }
        metaHashes[id] = -1
    }

    // MARK: Search

    struct Hit {
        let conversation: UUID
        let message: UUID
        let snippet: String
    }

    /// Messages containing every word of the query (accents and case ignored; the last word may be incomplete).
    func search(_ text: String, limit: Int = 60) -> [Hit] {
        guard let match = Self.ftsQuery(text, all: true) else { return [] }
        return hits("""
            SELECT m.conversation, m.id, snippet(messages_fts, 0, '«', '»', '…', 14) FROM messages_fts
            JOIN messages m ON m.rowid = messages_fts.rowid WHERE messages_fts MATCH ? ORDER BY bm25(messages_fts) LIMIT ?
            """, match, limit)
    }

    /// Passages of other conversations related to a question (any of its words, best first), for the agent.
    func related(to text: String, excluding conversation: UUID, limit: Int = 4) -> [Hit] {
        guard let match = Self.ftsQuery(text, all: false) else { return [] }
        return hits("""
            SELECT m.conversation, m.id, snippet(messages_fts, 0, '', '', '…', 40) FROM messages_fts
            JOIN messages m ON m.rowid = messages_fts.rowid WHERE messages_fts MATCH ? AND m.conversation != ?
            ORDER BY bm25(messages_fts) LIMIT ?
            """, match, limit, exclude: conversation.uuidString)
    }

    private func hits(_ sql: String, _ match: String, _ limit: Int, exclude: String? = nil) -> [Hit] {
        var result: [Hit] = []
        let values: [Value] = exclude.map { [.text(match), .text($0), .int(limit)] } ?? [.text(match), .int(limit)]
        query(sql, values) { row in
            guard let c = UUID(uuidString: row.text(0)), let m = UUID(uuidString: row.text(1)) else { return }
            result.append(Hit(conversation: c, message: m, snippet: row.text(2).replacingOccurrences(of: "\n", with: " ")))
        }
        return result
    }

    /// Words of 2 letters or more, quoted (no FTS syntax from the user), the last one as a prefix.
    static func ftsQuery(_ text: String, all: Bool) -> String? {
        let stop: Set<String> = ["les", "des", "une", "est", "pour", "que", "qui", "dans", "avec", "sur", "pas", "the", "and", "for",
                                 "you", "with", "this", "that", "what", "how", "comment", "quoi", "mon", "mes", "son", "ses"]
        var words = text.lowercased().components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_")).inverted)
            .filter { $0.count >= 2 }
        if !all { words = Array(words.filter { $0.count >= 4 && !stop.contains($0) }.prefix(12)) }
        guard !words.isEmpty else { return nil }
        let quoted = words.enumerated().map { i, w in "\"\(w)\"" + (all && i == words.count - 1 ? "*" : "") }
        return quoted.joined(separator: all ? " AND " : " OR ")
    }

    // MARK: Pins and glossaries

    func loadPins() -> [ChatPin] {
        var pins: [ChatPin] = []
        query("SELECT data FROM pins ORDER BY position") { row in
            if let data = row.data(0), let pin = try? JSONDecoder().decode(ChatPin.self, from: data) { pins.append(pin) }
        }
        return pins
    }

    func savePins(_ pins: [ChatPin]) {
        exec("BEGIN")
        exec("DELETE FROM pins")
        for (i, pin) in pins.enumerated() {
            if let data = try? JSONEncoder().encode(pin) {
                run("INSERT INTO pins(id, conversation, position, data) VALUES(?, ?, ?, ?)", .text(pin.id.uuidString),
                    .text(pin.conversation.uuidString), .int(i), .blob(data))
            }
        }
        exec("COMMIT")
    }

    func loadKnowledge(_ conversation: UUID) -> KnowledgeGraph? {
        var graph: KnowledgeGraph?
        query("SELECT data FROM knowledge WHERE conversation = ?", .text(conversation.uuidString)) { row in
            graph = row.data(0).flatMap { try? JSONDecoder().decode(KnowledgeGraph.self, from: $0) }
        }
        return graph
    }

    func saveKnowledge(_ graph: KnowledgeGraph, _ conversation: UUID) {
        guard let data = try? JSONEncoder().encode(graph) else { return }
        run("INSERT OR REPLACE INTO knowledge(conversation, data) VALUES(?, ?)", .text(conversation.uuidString), .blob(data))
    }

    func removeKnowledge(_ conversation: UUID) {
        run("DELETE FROM knowledge WHERE conversation = ?", .text(conversation.uuidString))
    }

    // MARK: Migration from the JSON files

    private func migrateIfNeeded() {
        var done = false
        query("SELECT value FROM settings WHERE key = 'migrated'") { _ in done = true }
        guard !done else { return }
        let fm = FileManager.default
        let conversations = Self.folder.appendingPathComponent("conversations.json")
        if let data = try? Data(contentsOf: conversations), let list = try? JSONDecoder().decode([SavedConversation].self, from: data) {
            sync(list)
            try? fm.moveItem(at: conversations, to: conversations.appendingPathExtension("migrated"))
        }
        let pins = Self.folder.appendingPathComponent("pins.json")
        if let data = try? Data(contentsOf: pins), let list = try? JSONDecoder().decode([ChatPin].self, from: data) {
            savePins(list)
            try? fm.moveItem(at: pins, to: pins.appendingPathExtension("migrated"))
        }
        let knowledge = Self.folder.appendingPathComponent("knowledge", isDirectory: true)
        if let files = try? fm.contentsOfDirectory(at: knowledge, includingPropertiesForKeys: nil) {
            for file in files where file.pathExtension == "json" {
                if let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                   let data = try? Data(contentsOf: file), let graph = try? JSONDecoder().decode(KnowledgeGraph.self, from: data) {
                    saveKnowledge(graph, id)
                }
            }
            try? fm.moveItem(at: knowledge, to: Self.folder.appendingPathComponent("knowledge.migrated", isDirectory: true))
        }
        run("INSERT OR REPLACE INTO settings(key, value) VALUES('migrated', ?)", .text(ISO8601DateFormatter().string(from: Date())))
        metaHashes = [:]; messagesHashes = [:]; messageHashes = [:]
    }

    // MARK: SQLite

    enum Value { case text(String), int(Int), blob(Data) }

    struct Row {
        let statement: OpaquePointer
        func text(_ i: Int32) -> String { sqlite3_column_text(statement, i).map { String(cString: $0) } ?? "" }
        func data(_ i: Int32) -> Data? {
            guard let bytes = sqlite3_column_blob(statement, i) else { return nil }
            return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, i)))
        }
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private func exec(_ sql: String) { sqlite3_exec(db, sql, nil, nil, nil) }

    private func prepare(_ sql: String, _ values: [Value]) -> OpaquePointer? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        for (i, value) in values.enumerated() {
            let index = Int32(i + 1)
            switch value {
            case .text(let s): sqlite3_bind_text(statement, index, s, -1, Self.transient)
            case .int(let n): sqlite3_bind_int64(statement, index, Int64(n))
            case .blob(let d): _ = d.withUnsafeBytes { sqlite3_bind_blob(statement, index, $0.baseAddress, Int32(d.count), Self.transient) }
            }
        }
        return statement
    }

    private func run(_ sql: String, _ values: Value...) {
        guard let statement = prepare(sql, values) else { return }
        sqlite3_step(statement)
        sqlite3_finalize(statement)
    }

    private func query(_ sql: String, _ values: Value..., each: (Row) -> Void) { query(sql, values, each: each) }

    private func query(_ sql: String, _ values: [Value], each: (Row) -> Void) {
        guard let statement = prepare(sql, values) else { return }
        while sqlite3_step(statement) == SQLITE_ROW { each(Row(statement: statement)) }
        sqlite3_finalize(statement)
    }
}
