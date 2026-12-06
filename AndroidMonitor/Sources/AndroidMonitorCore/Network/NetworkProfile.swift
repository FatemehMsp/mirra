import Foundation

/// A simulated network condition. Rates are in kilobits per second; `0` means unlimited.
public struct NetworkProfile: Sendable, Equatable, Identifiable, Codable {
    public var name: String
    public var latencyMs: Int
    public var downKbps: Int
    public var upKbps: Int
    /// Share (0–100) of new connections that fail immediately, to mimic a flaky link.
    public var failurePercent: Int
    public var offline: Bool

    public var id: String { name }

    public init(name: String, latencyMs: Int = 0, downKbps: Int = 0, upKbps: Int = 0, failurePercent: Int = 0, offline: Bool = false) {
        self.name = name
        self.latencyMs = latencyMs
        self.downKbps = downKbps
        self.upKbps = upKbps
        self.failurePercent = failurePercent
        self.offline = offline
    }

    public static let offlineProfile = NetworkProfile(name: "Offline", offline: true)
    public static let gprs = NetworkProfile(name: "GPRS", latencyMs: 500, downKbps: 50, upKbps: 20)
    public static let edge = NetworkProfile(name: "2G (EDGE)", latencyMs: 400, downKbps: 240, upKbps: 200)
    public static let threeG = NetworkProfile(name: "3G", latencyMs: 200, downKbps: 780, upKbps: 330)
    public static let slow4G = NetworkProfile(name: "Slow 4G", latencyMs: 150, downKbps: 1_600, upKbps: 750)
    public static let good4G = NetworkProfile(name: "Good 4G", latencyMs: 50, downKbps: 9_000, upKbps: 9_000)
    public static let flaky = NetworkProfile(name: "Flaky Wi‑Fi", latencyMs: 120, downKbps: 2_000, upKbps: 1_000, failurePercent: 20)

    public static let presets: [NetworkProfile] = [.offlineProfile, .gprs, .edge, .threeG, .slow4G, .good4G, .flaky]
}

public enum TrafficDirection: Sendable { case downstream, upstream }

/// Decides how long a chunk of proxied traffic must be held back. Pure arithmetic over an
/// injected clock so it is testable without sockets: every chunk waits for the link to
/// drain what is ahead of it (bandwidth), then for the propagation delay (latency).
public struct TrafficShaper: Sendable {
    public let profile: NetworkProfile
    private var linkFreeAt: [Bool: TimeInterval] = [:]

    public init(profile: NetworkProfile) { self.profile = profile }

    /// Seconds to wait from `now` before delivering `bytes` in `direction`.
    public mutating func delay(bytes: Int, direction: TrafficDirection, now: TimeInterval) -> TimeInterval {
        let kbps = direction == .downstream ? profile.downKbps : profile.upKbps
        let key = direction == .downstream
        var ready = now
        if kbps > 0 {
            let start = max(now, linkFreeAt[key] ?? now)
            let transfer = Double(bytes) * 8 / (Double(kbps) * 1_000)
            ready = start + transfer
            linkFreeAt[key] = ready
        }
        return max(0, ready - now) + Double(profile.latencyMs) / 1_000
    }

    /// Whether a new connection should be refused, given a roll in `0..<100`.
    public func shouldFail(roll: Int) -> Bool {
        profile.offline || roll < profile.failurePercent
    }
}
