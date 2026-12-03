import Foundation

/// Keeps one Playwright MCP server per chat conversation, so that Codex stays in the same Chrome tab from one turn
/// to the next.
///
/// Codex runs one process per turn. Launched by Codex, the browser server lived and died with that turn, and the
/// Playwright extension opened a new tab group at each connection. Here Notch starts the server itself (HTTP on a
/// loopback port, `--shared-browser-context`) and holds a session open on it, so the server keeps the extension
/// connection between turns: each Codex turn connects to it as a client and finds the tab it left.
///
/// A new conversation gets its own server, so an unrelated subject opens a new tab. A server stops after
/// `idleLimit` without a browser turn, when Notch quits, or if Notch dies (its stdin closes).
@MainActor
enum CodexBrowser {
    /// The server stays up this long after the last browser turn of its conversation.
    static let idleLimit: TimeInterval = 15 * 60
    /// At most this many conversations keep a browser connection at the same time.
    static let maxServers = 3

    private static var servers: [UUID: Server] = [:]

    /// Calls `ready` with the URL Codex connects to for this conversation, or nil when the server could not start
    /// (Codex then launches its own server for the turn, as before).
    static func endpoint(for conversation: UUID, ready: @escaping (URL?) -> Void) {
        if let server = servers[conversation], server.isRunning {
            server.touch()
            server.whenReady(ready)
            return
        }
        servers[conversation]?.stop()
        if servers.count >= maxServers, let oldest = servers.min(by: { $0.value.lastUse < $1.value.lastUse }) {
            oldest.value.stop()
            servers[oldest.key] = nil
        }
        guard let server = Server(onStop: { servers[conversation] = nil }) else { return ready(nil) }
        servers[conversation] = server
        server.whenReady(ready)
    }

    /// Captures the page Codex is on for this conversation, after one of its browser actions: the chat shows it, so
    /// the user follows along without switching to Chrome. Writes a JPEG at `file`; `done` gets the page's title
    /// and address, or nil when there is nothing to show.
    /// Codex has just used the browser in this conversation: keep that browser connection for the next turns.
    static func join(_ conversation: UUID) {
        guard let server = servers[conversation], server.isRunning else { return }
        server.join()
    }

    static func capture(for conversation: UUID, to file: URL, done: @escaping (_ title: String?, _ page: String?) -> Void) -> Bool {
        guard let server = servers[conversation], server.isRunning else { return false }
        server.capture(to: file, done: done)
        return true
    }

    /// Stops every server (Notch is quitting).
    static func stopAll() {
        servers.values.forEach { $0.stop() }
        servers = [:]
    }

    @MainActor
    final class Server {
        private let process = Process()
        private let input = Pipe()
        private let output = Pipe()
        private var url: URL?
        private var failed = false
        private var waiting: [(URL?) -> Void] = []
        private var buffer = ""
        private var idle: DispatchWorkItem?
        private var keeper: URLSession?
        private let onStop: () -> Void
        private(set) var lastUse = Date()

        var isRunning: Bool { process.isRunning && !failed }

        init?(onStop: @escaping () -> Void) {
            self.onStop = onStop
            guard let node = CLIRunner.executable("node"),
                  FileManager.default.fileExists(atPath: CLIRunner.browserMCP.path) else { return nil }
            // The shell keeps Notch's pipe open on `cat`: when Notch closes it (or dies), the server stops too.
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", "\"$0\" \"$1\" --extension --port 0 --shared-browser-context & pid=$!; cat >/dev/null; kill $pid",
                                 node, CLIRunner.browserMCP.path]
            process.currentDirectoryURL = CLIRunner.workspace
            var env = CLIRunner.environment
            // The user's Chrome, given by path: Playwright then skips reading Chrome's profile folder and opens its
            // connect page in the running Chrome, where the extension answers.
            let chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
            if FileManager.default.isExecutableFile(atPath: chrome) { env["PLAYWRIGHT_MCP_EXECUTABLE_PATH"] = chrome }
            if let token = CLIRunner.browserToken { env["PLAYWRIGHT_MCP_EXTENSION_TOKEN"] = token }
            process.environment = env
            process.standardInput = input
            process.standardOutput = output
            process.standardError = output
            // The server prints "Listening on http://localhost:<port>" once it accepts connections.
            output.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                let text = String(decoding: data, as: UTF8.self)
                Task { @MainActor in self?.read(text, ended: data.isEmpty) }
            }
            process.terminationHandler = { [weak self] _ in Task { @MainActor in self?.ended() } }
            do { try process.run() } catch { return nil }
            touch()
            // Startup guard: a server that never says where it listens is abandoned.
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                guard let self, self.url == nil, !self.failed else { return }
                self.stop()
            }
        }

        func whenReady(_ ready: @escaping (URL?) -> Void) {
            if let url { return ready(url) }
            if failed { return ready(nil) }
            waiting.append(ready)
        }

        /// A browser turn starts: the idle countdown starts again.
        func touch() {
            lastUse = Date()
            idle?.cancel()
            let item = DispatchWorkItem { [weak self] in self?.stop() }
            idle = item
            DispatchQueue.main.asyncAfter(deadline: .now() + CodexBrowser.idleLimit, execute: item)
        }

        func stop() {
            idle?.cancel()
            keeper?.invalidateAndCancel()
            keeper = nil
            output.fileHandleForReading.readabilityHandler = nil
            try? input.fileHandleForWriting.close()   // `cat` returns, the shell stops the server
            ended()
        }

        private func read(_ text: String, ended: Bool) {
            if ended { output.fileHandleForReading.readabilityHandler = nil; return }
            guard url == nil else { return }
            buffer += text
            guard let match = buffer.firstMatch(of: #/Listening on (http://(?:localhost|127\.0\.0\.1):\d+)/#),
                  let found = URL(string: String(match.1) + "/mcp") else { return }
            buffer = ""
            url = found
            hold(found)
            let callbacks = waiting
            waiting = []
            callbacks.forEach { $0(found) }
        }

        private func ended() {
            guard !failed else { return }
            failed = true
            let callbacks = waiting
            waiting = []
            callbacks.forEach { $0(nil) }
            onStop()
        }

        private var sessionID: String?
        private var held = false
        private var tabCount = 0
        private var capturing = false
        private var nextCapture: (URL, (String?, String?) -> Void)?

        /// Opens Notch's own session on the server and connects it to Chrome. While this session is open, the
        /// browser connection outlives each Codex turn (the server closes it when its last client leaves).
        private var sessionOpen = false
        private var joining = false

        /// Opens Notch's own session on the server, without touching Chrome: a message that never uses the browser
        /// must not open a tab. Chrome is joined only after Codex's first browser action (`join`).
        private func hold(_ url: URL) {
            keeper = URLSession(configuration: .ephemeral)
            post(["jsonrpc": "2.0", "id": 1, "method": "initialize",
                  "params": ["protocolVersion": "2025-03-26", "capabilities": [String: Any](),
                             "clientInfo": ["name": "Notch", "version": "1"]]]) { [weak self] _ in
                self?.post(["jsonrpc": "2.0", "method": "notifications/initialized"]) { _ in
                    guard let self else { return }
                    self.sessionOpen = true
                    if self.nextCapture != nil { self.join() }
                }
            }
        }

        /// Codex used the browser: Notch's session joins the browser Codex opened (listing the tabs is read-only
        /// and opens nothing new), so the connection — and the tab — outlive Codex's turn.
        func join() {
            guard sessionOpen, !held, !joining else { return }
            joining = true
            call("browser_tabs", ["action": "list"]) { [weak self] _ in
                guard let self else { return }
                self.joining = false
                self.held = true
                if let (file, done) = self.nextCapture { self.nextCapture = nil; self.capture(to: file, done: done) }
            }
        }

        /// One capture at a time; a request made meanwhile replaces the waiting one (only the latest page matters).
        func capture(to file: URL, done: @escaping (String?, String?) -> Void) {
            guard held, !capturing else { nextCapture = (file, done); join(); return }
            capturing = true
            call("browser_tabs", ["action": "list"]) { [weak self] tabs in
                guard let self else { return }
                // "- 0: (current) [Title](https://…)", one line per tab of the agent's group.
                let lines = tabs?.split(separator: "\n").filter { $0.contains("](") } ?? []
                // Each client of the server has its own current tab: when Codex opens a new tab, Notch's session
                // stays on the old one and the preview would freeze. Follow the newest tab when the count grows.
                if lines.count > self.tabCount, lines.count > 1, lines.last?.contains("(current)") == false {
                    self.tabCount = lines.count
                    self.call("browser_tabs", ["action": "select", "index": lines.count - 1]) { _ in
                        self.capturing = false
                        self.capture(to: file, done: done)
                    }
                    return
                }
                self.tabCount = lines.count
                let current = lines.first { $0.contains("(current)") }
                    .flatMap { $0.firstMatch(of: #/\(current\) \[(.*)\]\((.*)\)/#) }
                self.call("browser_take_screenshot", ["type": "jpeg"]) { [weak self] result in
                    guard let self else { return }
                    var shown = false
                    // The server saves the screenshot under its working folder and gives the relative path.
                    if let match = result?.firstMatch(of: #/\]\((\.playwright-mcp/[^)\s]+\.jpe?g)\)/#) {
                        let shot = CLIRunner.workspace.appendingPathComponent(String(match.1))
                        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try? FileManager.default.removeItem(at: file)
                        shown = (try? FileManager.default.moveItem(at: shot, to: file)) != nil
                    }
                    let page = current.map { String($0.2) }
                    done(shown ? current.map { String($0.1) } : nil, shown ? page : nil)
                    self.capturing = false
                    if let (file, done) = self.nextCapture { self.nextCapture = nil; self.capture(to: file, done: done) }
                }
            }
        }

        /// Calls a tool on Notch's session; `done` gets the text of the result (main thread).
        private func call(_ name: String, _ arguments: [String: Any], done: @escaping (String?) -> Void) {
            post(["jsonrpc": "2.0", "id": Int.random(in: 10...Int(Int32.max)), "method": "tools/call",
                  "params": ["name": name, "arguments": arguments]]) { data in
                // Streamable HTTP answers with server-sent events: the JSON-RPC response is on a "data:" line.
                let text = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
                let json = text.split(separator: "\n").last { $0.hasPrefix("data:") }.map { String($0.dropFirst(5)) } ?? text
                let object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
                let content = (object?["result"] as? [String: Any])?["content"] as? [[String: Any]]
                done(content?.compactMap { $0["text"] as? String }.joined(separator: "\n"))
            }
        }

        private func post(_ body: [String: Any], then next: @escaping (Data?) -> Void) {
            guard let url, let keeper else { return next(nil) }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
            if let sessionID { request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id") }
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            request.timeoutInterval = 60
            keeper.dataTask(with: request) { data, response, _ in
                let id = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Mcp-Session-Id")
                Task { @MainActor [weak self] in
                    if let self, self.sessionID == nil { self.sessionID = id }
                    next(data)
                }
            }.resume()
        }
    }
}
