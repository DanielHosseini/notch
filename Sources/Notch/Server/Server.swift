import Foundation
import Network

// Minimal HTTP/1.1 over NWListener, loopback only, one request per connection.
// Routes: POST /event (hook events; `?hold=1` may be held until the user answers) and POST /status.
final class Server {
    let store: Store
    let listener: NWListener
    static let maxRequest = 4 << 20 // hook payloads are small; anything bigger is not a hook

    init(store: Store, port: UInt16) throws {
        self.store = store
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        listener = try NWListener(using: params)
        // A taken port shows up here, not as a throw. Another copy is running: exit 0 so launchd doesn't respawn us.
        listener.stateUpdateHandler = { state in
            if case .failed(let e) = state { NSLog("notch: cannot listen on \(port): \(e)"); exit(0) }
        }
        listener.newConnectionHandler = { [weak self] c in
            c.start(queue: .main)
            self?.read(c, Data())
            // Drop clients that never finish sending a request.
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { if c.state != .cancelled, !(self?.held.contains(ObjectIdentifier(c)) ?? false) { c.cancel() } }
        }
        listener.start(queue: .main)
    }

    private var held = Set<ObjectIdentifier>() // connections waiting on a click; exempt from the idle timeout

    func read(_ c: NWConnection, _ buf: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, err in
            guard let self else { return }
            var buf = buf
            if let data { buf.append(data) }
            if let req = Self.parse(buf) { return self.handle(c, req) }
            if done || err != nil || buf.count > Self.maxRequest { return c.cancel() }
            self.read(c, buf)
        }
    }

    struct Request { var method: String; var path: String; var query: String; var headers: [String: String]; var body: Data }

    static func parse(_ buf: Data) -> Request? {
        guard let end = buf.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: buf[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let first = lines.first?.split(separator: " ") ?? []
        let target = first.dropFirst().first.map(String.init) ?? "/"
        let parts = target.split(separator: "?", maxSplits: 1).map(String.init)
        var headers: [String: String] = [:]
        for l in lines.dropFirst() {
            let kv = l.split(separator: ":", maxSplits: 1)
            if kv.count == 2 { headers[kv[0].lowercased()] = kv[1].trimmingCharacters(in: .whitespaces) }
        }
        let len = max(0, Int(headers["content-length"] ?? "") ?? 0)
        let body = buf[end.upperBound...]
        guard body.count >= len else { return nil }
        return Request(method: first.first.map(String.init) ?? "", path: parts.first ?? "/", query: parts.count > 1 ? parts[1] : "", headers: headers, body: Data(body.prefix(len)))
    }

    func handle(_ c: NWConnection, _ req: Request) {
        var replied = false
        let reply: (String) -> Void = { [weak self] text in
            guard !replied else { return }
            replied = true
            self?.held.remove(ObjectIdentifier(c))
            let b = Data(text.utf8)
            var r = Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(b.count)\r\nConnection: close\r\n\r\n".utf8)
            r.append(b)
            c.send(content: r, completion: .contentProcessed { _ in c.cancel() })
        }
        // Browsers always send Origin on cross-site POSTs; hooks and curl don't. Refuse web pages.
        // A loopback Host also stops DNS rebinding (a page whose own hostname now points at 127.0.0.1).
        guard req.method == "POST", req.headers["origin"] == nil, Self.loopback(req.headers["host"]),
              let j = (try? JSONSerialization.jsonObject(with: req.body)) as? [String: Any] else { return reply("") }
        switch req.path {
        case "/status":
            store.status(j, term: Self.env(req.headers["x-term"]).flatMap(Self.terminalID), prog: Self.env(req.headers["x-prog"]))
            reply("")
        case "/event":
            let before = store.approvals.count
            store.event(j, term: Self.env(req.headers["x-term"]).flatMap(Self.terminalID), prog: Self.env(req.headers["x-prog"]),
                        hold: req.query.contains("hold=1"), reply: reply)
            if !replied, store.approvals.count > before, let a = store.approvals.last {
                held.insert(ObjectIdentifier(c))
                watchClose(c, a.id)
            }
        default: reply("")
        }
    }

    // Header values come from `$VAR` substitution; an unset var may arrive empty or as the literal `$VAR`.
    static func env(_ v: String?) -> String? {
        guard let v, !v.isEmpty, !v.hasPrefix("$") else { return nil }
        return v
    }

    // No Host (HTTP/1.0, nc) is fine; a browser always sends one.
    static func loopback(_ host: String?) -> Bool {
        guard let h = host?.lowercased() else { return true }
        return ["127.0.0.1", "localhost", "[::1]"].contains { h == $0 || h.hasPrefix($0 + ":") }
    }

    // The terminal id ends up as an argument to herdr-app: keep it to id characters, never an option.
    static func terminalID(_ v: String) -> String? {
        v.count <= 128 && !v.hasPrefix("-") && v.unicodeScalars.allSatisfy({ $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "._:-".unicodeScalars.contains($0)) }) ? v : nil
    }

    // The hook hung up (Claude timed it out, or the user answered in the terminal): drop the card.
    func watchClose(_ c: NWConnection, _ id: UUID) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] _, _, done, err in
            guard let self, self.store.approvals.contains(where: { $0.id == id }) else { return }
            if done || err != nil {
                self.held.remove(ObjectIdentifier(c))
                self.store.drop(id)
                c.cancel()
            } else { self.watchClose(c, id) }
        }
    }
}
