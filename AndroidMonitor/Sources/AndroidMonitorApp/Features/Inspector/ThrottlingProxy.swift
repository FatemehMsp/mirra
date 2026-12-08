import Foundation
import Network

/// A small HTTP / HTTPS (CONNECT) forward proxy on localhost that delays and rate-limits
/// traffic according to a `NetworkProfile`. The profile can be swapped while running.
final class ThrottlingProxy: @unchecked Sendable {
    private let queue = DispatchQueue(label: "mirra.throttling-proxy")
    private let lock = NSLock()
    private var shaper: TrafficShaper
    private var listener: NWListener?
    private(set) var port: Int = 0

    private var rules: [FaultRule] = []
    private var counter = 0
    /// Called (from the proxy's queue) when a connection is refused or finishes.
    var onEvent: (@Sendable (NetworkEvent) -> Void)?

    init(profile: NetworkProfile) { shaper = TrafficShaper(profile: profile) }

    func setRules(_ new: [FaultRule]) { lock.lock(); rules = new; lock.unlock() }
    private func currentRules() -> [FaultRule] { lock.lock(); defer { lock.unlock() }; return rules }
    private func nextID() -> Int { lock.lock(); defer { lock.unlock() }; counter += 1; return counter }
    private func emit(_ event: NetworkEvent) { onEvent?(event) }

    func update(_ profile: NetworkProfile) {
        lock.lock(); shaper = TrafficShaper(profile: profile); lock.unlock()
    }

    private func nextDelay(bytes: Int, _ direction: TrafficDirection) -> TimeInterval {
        lock.lock(); defer { lock.unlock() }
        return shaper.delay(bytes: bytes, direction: direction, now: Date().timeIntervalSinceReferenceDate)
    }

    private func shouldFail() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return shaper.shouldFail(roll: Int.random(in: 0..<100))
    }

    /// Starts on a free port and returns it.
    func start() async throws -> Int {
        let listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        let port: Int = try await withCheckedThrowingContinuation { continuation in
            let resumed = OnceFlag()
            listener.stateUpdateHandler = { state in
                guard !resumed.isSet else { return }
                switch state {
                case .ready:
                    resumed.set()
                    continuation.resume(returning: Int(listener.port?.rawValue ?? 0))
                case .failed(let error):
                    resumed.set()
                    continuation.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
        self.listener = listener
        self.port = port
        return port
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    // MARK: - Connections

    /// Per-connection bookkeeping; reports one final event when the connection closes.
    private final class Tracker: @unchecked Sendable {
        private let lock = NSLock()
        private var event: NetworkEvent
        private var finished = false
        private let report: @Sendable (NetworkEvent) -> Void
        init(event: NetworkEvent, report: @escaping @Sendable (NetworkEvent) -> Void) { self.event = event; self.report = report }

        func add(_ bytes: Int, _ direction: TrafficDirection) {
            lock.lock(); defer { lock.unlock() }
            if direction == .upstream { event.bytesUp += bytes } else { event.bytesDown += bytes }
        }
        func finish(_ outcome: NetworkEvent.Outcome? = nil) {
            lock.lock()
            guard !finished else { lock.unlock(); return }
            finished = true
            if let outcome { event.outcome = outcome }
            event.duration = Date().timeIntervalSince(event.startedAt)
            let final = event
            lock.unlock()
            report(final)
        }
    }

    private func accept(_ client: NWConnection) {
        client.start(queue: queue)
        let id = nextID()
        if shouldFail() {
            emit(NetworkEvent(id: id, startedAt: Date(), host: "—", port: 0, isTunnel: false, method: "—", duration: 0, outcome: .failed))
            client.cancel(); return
        }
        client.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, _, error in
            guard let self, let data, error == nil, let target = Self.target(of: data) else { client.cancel(); return }
            let (method, path) = Self.requestLine(of: data)
            let tracker = Tracker(event: NetworkEvent(id: id, startedAt: Date(), host: target.host, port: Int(target.port), isTunnel: target.isTunnel,
                                                       method: method, path: target.isTunnel ? "" : path, bytesUp: data.count),
                                  report: { [weak self] in self?.emit($0) })
            if let rule = FaultRule.firstMatch(self.currentRules(), host: target.host) {
                // HTTPS is opaque, so a status can only be injected into plain HTTP; tunnels are refused.
                let code: Int
                var outcome = NetworkEvent.Outcome.blocked
                switch rule.action {
                case .block: code = 403
                case .status(let status): if target.isTunnel { code = 502 } else { code = status; outcome = .injected(status) }
                }
                let reply = "HTTP/1.1 \(code) \(HTTPURLResponse.localizedString(forStatusCode: code).capitalized)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                client.send(content: Data(reply.utf8), completion: .contentProcessed { _ in
                    tracker.finish(outcome); client.cancel()
                })
                return
            }
            let upstream = NWConnection(host: NWEndpoint.Host(target.host), port: NWEndpoint.Port(rawValue: target.port) ?? 80, using: .tcp)
            upstream.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    upstream.stateUpdateHandler = nil
                    if target.isTunnel {
                        client.send(content: Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8), completion: .contentProcessed { _ in
                            self.pipe(client, upstream, .upstream, tracker)
                            self.pipe(upstream, client, .downstream, tracker)
                        })
                    } else {
                        self.forward(Self.originForm(of: data), to: upstream, .upstream, tracker) {
                            self.pipe(client, upstream, .upstream, tracker)
                            self.pipe(upstream, client, .downstream, tracker)
                        }
                    }
                case .failed, .cancelled:
                    tracker.finish(.failed)
                    client.cancel()
                default: break
                }
            }
            upstream.start(queue: self.queue)
        }
    }

    private func forward(_ data: Data, to connection: NWConnection, _ direction: TrafficDirection, _ tracker: Tracker, then next: (@Sendable () -> Void)? = nil) {
        let delay = nextDelay(bytes: data.count, direction)
        tracker.add(data.count, direction)
        queue.asyncAfter(deadline: .now() + delay) {
            connection.send(content: data, completion: .contentProcessed { _ in next?() })
        }
    }

    private func pipe(_ source: NWConnection, _ destination: NWConnection, _ direction: TrafficDirection, _ tracker: Tracker) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                self.forward(data, to: destination, direction, tracker)
            }
            if isComplete || error != nil {
                // Close only after everything already queued has been delivered: the zero-byte
                // delay is the remaining backlog plus latency for this direction.
                let drain = self.nextDelay(bytes: 0, direction) + 0.2
                self.queue.asyncAfter(deadline: .now() + drain) { tracker.finish(); source.cancel(); destination.cancel() }
            } else {
                self.pipe(source, destination, direction, tracker)
            }
        }
    }

    /// `("GET", "/path")` from the first request line; `("CONNECT", "")` for tunnels.
    static func requestLine(of data: Data) -> (String, String) {
        guard let line = String(data: data.prefix(2_048), encoding: .utf8)?.components(separatedBy: "\r\n").first else { return ("?", "") }
        let parts = line.split(separator: " ")
        guard parts.count >= 2 else { return ("?", "") }
        if parts[0] == "CONNECT" { return ("CONNECT", "") }
        let url = URL(string: String(parts[1]))
        return (String(parts[0]), (url?.path.isEmpty ?? true ? "/" : url!.path) + (url?.query.map { "?" + $0 } ?? ""))
    }

    // MARK: - Request parsing

    /// Rewrites `GET http://host/path HTTP/1.1` to `GET /path HTTP/1.1` (what origin servers
    /// expect) and drops the proxy-only `Proxy-Connection` header.
    static func originForm(of data: Data) -> Data {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)),
              let head = String(data: data[..<headerEnd.lowerBound], encoding: .utf8) else { return data }
        var lines = head.components(separatedBy: "\r\n")
        let parts = lines[0].split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard parts.count == 3, let url = URL(string: parts[1]), url.host != nil else { return data }
        var path = url.path.isEmpty ? "/" : url.path
        if let query = url.query { path += "?" + query }
        lines[0] = "\(parts[0]) \(path) \(parts[2])"
        lines.removeAll { $0.lowercased().hasPrefix("proxy-connection:") }
        return Data(lines.joined(separator: "\r\n").utf8) + data[headerEnd.lowerBound...]
    }

    struct Target: Equatable { let host: String; let port: UInt16; let isTunnel: Bool }

    /// Reads the proxy request line: `CONNECT host:443 HTTP/1.1` or `GET http://host[:port]/path HTTP/1.1`.
    static func target(of data: Data) -> Target? {
        guard let text = String(data: data.prefix(2_048), encoding: .utf8) ?? String(data: data.prefix(2_048), encoding: .isoLatin1),
              let line = text.components(separatedBy: "\r\n").first else { return nil }
        let parts = line.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        if parts[0] == "CONNECT" {
            let hostPort = parts[1].split(separator: ":", maxSplits: 1)
            guard let host = hostPort.first else { return nil }
            return Target(host: String(host), port: hostPort.count > 1 ? UInt16(hostPort[1]) ?? 443 : 443, isTunnel: true)
        }
        guard let url = URL(string: String(parts[1])), let host = url.host else { return nil }
        return Target(host: host, port: UInt16(url.port ?? 80), isTunnel: false)
    }
}

private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func set() { lock.lock(); value = true; lock.unlock() }
}
