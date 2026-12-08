import Foundation

/// One request seen by the throttling proxy.
public struct NetworkEvent: Sendable, Identifiable, Equatable {
    public enum Outcome: Sendable, Equatable { case ok, blocked, failed, injected(Int) }
    public let id: Int
    public let startedAt: Date
    public var host: String
    public var port: Int
    public var isTunnel: Bool
    public var method: String
    public var path: String
    public var bytesUp: Int
    public var bytesDown: Int
    public var duration: TimeInterval?
    public var outcome: Outcome

    public init(id: Int, startedAt: Date, host: String, port: Int, isTunnel: Bool, method: String, path: String = "",
                bytesUp: Int = 0, bytesDown: Int = 0, duration: TimeInterval? = nil, outcome: Outcome = .ok) {
        self.id = id; self.startedAt = startedAt; self.host = host; self.port = port; self.isTunnel = isTunnel
        self.method = method; self.path = path; self.bytesUp = bytesUp; self.bytesDown = bytesDown
        self.duration = duration; self.outcome = outcome
    }
}

/// Makes a specific host misbehave: refuse it, or answer plain-HTTP requests with a fixed status.
public struct FaultRule: Sendable, Equatable, Identifiable, Codable {
    public enum Action: Sendable, Equatable, Codable { case block, status(Int) }
    public var pattern: String
    public var action: Action
    public var id: String { pattern }

    public init(pattern: String, action: Action) { self.pattern = pattern; self.action = action }

    /// `example.com` matches that host and its subdomains; `*.example.com` only subdomains;
    /// `*` everything. Case-insensitive.
    public func matches(host: String) -> Bool {
        let h = host.lowercased(), p = pattern.lowercased().trimmingCharacters(in: .whitespaces)
        if p.isEmpty { return false }
        if p == "*" { return true }
        if p.hasPrefix("*.") { return h.hasSuffix(String(p.dropFirst(1))) }
        return h == p || h.hasSuffix("." + p)
    }

    public static func firstMatch(_ rules: [FaultRule], host: String) -> FaultRule? {
        rules.first { $0.matches(host: host) }
    }
}

/// A timed sequence of network conditions, e.g. "3G for 30 s, offline for 10 s, back to good 4G".
public struct NetworkScenario: Sendable, Equatable, Identifiable, Codable {
    public struct Step: Sendable, Equatable, Codable {
        public var profile: NetworkProfile
        public var seconds: Int
        public init(profile: NetworkProfile, seconds: Int) { self.profile = profile; self.seconds = seconds }
    }

    public var name: String
    public var steps: [Step]
    public var loops: Bool
    public var id: String { name }

    public init(name: String, steps: [Step], loops: Bool = false) { self.name = name; self.steps = steps; self.loops = loops }

    public var totalSeconds: Int { steps.reduce(0) { $0 + max($1.seconds, 0) } }

    /// The step active `elapsed` seconds after the start, or nil once a non-looping scenario has ended.
    public func step(at elapsed: TimeInterval) -> (index: Int, step: Step)? {
        let total = Double(totalSeconds)
        guard !steps.isEmpty, total > 0, elapsed >= 0 else { return nil }
        if !loops && elapsed >= total { return nil }
        var t = loops ? elapsed.truncatingRemainder(dividingBy: total) : elapsed
        for (index, step) in steps.enumerated() {
            t -= Double(max(step.seconds, 0))
            if t < 0 { return (index, step) }
        }
        return nil
    }

    public static let presets: [NetworkScenario] = [
        NetworkScenario(name: "Elevator", steps: [
            .init(profile: .good4G, seconds: 15), .init(profile: .offlineProfile, seconds: 10), .init(profile: .good4G, seconds: 15)]),
        NetworkScenario(name: "Metro commute", steps: [
            .init(profile: .slow4G, seconds: 20), .init(profile: .edge, seconds: 10), .init(profile: .offlineProfile, seconds: 15), .init(profile: .threeG, seconds: 20)], loops: true),
        NetworkScenario(name: "Weak Wi‑Fi", steps: [
            .init(profile: .flaky, seconds: 30), .init(profile: .gprs, seconds: 10)], loops: true),
    ]
}
