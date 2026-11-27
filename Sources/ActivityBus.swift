import Foundation
import Darwin

/// Bus d'activités : petit serveur HTTP/1.1 sur un socket Unix réservé à l'utilisateur (droits 0600).
/// Entièrement évènementiel (sources GCD sur les descripteurs) : aucun coût tant que personne n'écrit.
///
///   GET    /health                      état du bus
///   GET    /activities                  activités en cours
///   PUT    /activities/{id}             crée ou met à jour (JSON : voir ActivityInput)
///   DELETE /activities/{id}             termine
///   POST   /hooks/claude-code           évènement brut d'un hook Claude Code (JSON sur l'entrée standard du hook)
///
/// Exemple : curl --unix-socket "$HOME/Library/Application Support/Notch/bus.sock" http://notch/health
final class ActivityBus {
    struct Request {
        let method: String
        let path: String
        let headers: [String: String]
        let body: Data
    }
    struct Response {
        var status: Int
        var json: Any
    }

    static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Notch")
    }
    static var socketPath: String { directory.appendingPathComponent("bus.sock").path }

    private let queue = DispatchQueue(label: "notch.bus", qos: .utility)
    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private var clients: [Int32: Client] = [:]
    /// Traite une requête sur le fil principal. La réponse peut être donnée plus tard (demande d'autorisation
    /// tenue ouverte jusqu'à votre clic) : la connexion attend alors sans rien consommer.
    typealias Respond = (Response) -> Void
    private let handler: @MainActor (Request, @escaping Respond) -> Void
    private static let maxBody = 4 * 1024 * 1024

    init(handler: @escaping @MainActor (Request, @escaping Respond) -> Void) {
        self.handler = handler
    }

    func start() throws {
        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        let path = Self.socketPath
        unlink(path)
        listenFD = socket(AF_UNIX, SOCK_STREAM, 0)
        guard listenFD >= 0 else { throw POSIXError(.EIO) }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { throw POSIXError(.ENAMETOOLONG) }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listenFD, $0, size) } }
        guard bound == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        chmod(path, 0o600)
        guard listen(listenFD, 16) == 0 else { throw POSIXError(.EIO) }
        _ = fcntl(listenFD, F_SETFL, O_NONBLOCK)

        let source = DispatchSource.makeReadSource(fileDescriptor: listenFD, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptAll() }
        source.resume()
        acceptSource = source
    }

    // MARK: Connexions

    private final class Client {
        let fd: Int32
        var buffer = Data()
        var source: DispatchSourceRead?
        var sentContinue = false
        var parsed = false
        init(fd: Int32) { self.fd = fd }
    }

    private func acceptAll() {
        while true {
            let fd = accept(listenFD, nil, nil)
            guard fd >= 0 else { return }
            _ = fcntl(fd, F_SETFL, O_NONBLOCK)
            var on: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            let client = Client(fd: fd)
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler { [weak self] in self?.read(client) }
            source.setCancelHandler { close(fd) }
            client.source = source
            clients[fd] = client
            source.resume()
            // Un client qui n'a pas fini d'envoyer sa requête au bout de 3 s est fermé
            // (une requête complète peut, elle, attendre sa réponse).
            queue.asyncAfter(deadline: .now() + 3) { [weak self] in
                if !client.parsed { self?.finish(client) }
            }
        }
    }

    private func read(_ client: Client) {
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        let n = Darwin.read(client.fd, &chunk, chunk.count)
        if n <= 0 { finish(client); return }
        client.buffer.append(chunk, count: n)
        guard client.buffer.count <= Self.maxBody + 16_384 else { reply(client, Response(status: 413, json: ["error": "too large"])); return }
        guard let request = parse(client) else { return }   // requête incomplète : on attend la suite
        client.parsed = true
        let handler = self.handler
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                var answered = false
                handler(request) { response in
                    guard !answered else { return }   // une seule réponse par requête
                    answered = true
                    self.queue.async { self.reply(client, response) }
                }
            }
        }
    }

    /// Analyse la requête si elle est complète (en-têtes + corps de Content-Length octets).
    private func parse(_ client: Client) -> Request? {
        let separator = Data("\r\n\r\n".utf8)
        guard let end = client.buffer.range(of: separator) else { return nil }
        let head = String(decoding: client.buffer[..<end.lowerBound], as: UTF8.self)
        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ")
        guard requestLine.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        if headers["expect"]?.lowercased() == "100-continue", !client.sentContinue {
            client.sentContinue = true
            write(client.fd, Data("HTTP/1.1 100 Continue\r\n\r\n".utf8))
        }
        let bodyStart = end.upperBound
        guard client.buffer.count - bodyStart >= length else { return nil }
        let body = client.buffer.subdata(in: bodyStart..<(bodyStart + length))
        client.buffer.removeAll()
        return Request(method: String(requestLine[0]).uppercased(), path: String(requestLine[1]), headers: headers, body: body)
    }

    private func reply(_ client: Client, _ response: Response) {
        // Connexion déjà fermée par le client (son numéro a pu être réutilisé) : on n'écrit rien.
        guard clients[client.fd] === client else { return }
        let body = (try? JSONSerialization.data(withJSONObject: response.json, options: [.sortedKeys])) ?? Data("{}".utf8)
        let reason = [200: "OK", 201: "Created", 204: "No Content", 400: "Bad Request", 404: "Not Found", 413: "Payload Too Large"][response.status] ?? "OK"
        var data = Data("HTTP/1.1 \(response.status) \(reason)\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
        data.append(body)
        write(client.fd, data)
        finish(client)
    }

    private func write(_ fd: Int32, _ data: Data) {
        data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let n = Darwin.write(fd, raw.baseAddress! + offset, raw.count - offset)
                if n > 0 { offset += n; continue }
                // Non-blocking socket with a full buffer (a long conversation): wait until it drains, 2 s at most.
                guard n < 0, errno == EAGAIN || errno == EWOULDBLOCK else { break }
                var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                if poll(&pfd, 1, 2000) <= 0 { break }
            }
        }
    }

    private func finish(_ client: Client) {
        guard clients.removeValue(forKey: client.fd) != nil else { return }
        client.source?.cancel()
    }
}
