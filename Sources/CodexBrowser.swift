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

        /// Opens Notch's own session on the server and connects it to Chrome. While this session is open, the
        /// browser connection outlives each Codex turn (the server closes it when its last client leaves).
        private func hold(_ url: URL) {
            let session = URLSession(configuration: .ephemeral)
            keeper = session
            var sessionID: String?
            func post(_ body: [String: Any], then next: (() -> Void)? = nil) {
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
                if let sessionID { request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id") }
                request.httpBody = try? JSONSerialization.data(withJSONObject: body)
                request.timeoutInterval = 60
                session.dataTask(with: request) { _, response, _ in
                    if sessionID == nil { sessionID = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Mcp-Session-Id") }
                    next?()
                }.resume()
            }
            post(["jsonrpc": "2.0", "id": 1, "method": "initialize",
                  "params": ["protocolVersion": "2025-03-26", "capabilities": [String: Any](),
                             "clientInfo": ["name": "Notch", "version": "1"]]]) {
                post(["jsonrpc": "2.0", "method": "notifications/initialized"]) {
                    // Listing the tabs is read-only; it makes the server connect this session to Chrome.
                    post(["jsonrpc": "2.0", "id": 2, "method": "tools/call",
                          "params": ["name": "browser_tabs", "arguments": ["action": "list"]]])
                }
            }
        }
    }
}
