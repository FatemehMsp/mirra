import Foundation

/// Routes a phone's HTTP(S) traffic through a proxy running on the computer so it can be
/// slowed down or cut. No root is needed: the phone's global proxy points at `localhost:port`
/// and `adb reverse` tunnels that port back to the computer (works over USB and Wi‑Fi adb).
///
/// Only apps that honour the system proxy are affected (OkHttp, HttpURLConnection, WebView,
/// Chrome); raw sockets and QUIC bypass it.
public struct NetworkConditionService: Sendable {
    private let adb: any ADBServing
    private let serial: String

    public init(adb: any ADBServing, serial: String) {
        self.adb = adb
        self.serial = serial
    }

    public func route(throughPort port: Int) async throws {
        _ = try await adb.run(serial: serial, arguments: ["reverse", "tcp:\(port)", "tcp:\(port)"], timeout: .seconds(10))
        _ = try await adb.run(serial: serial, arguments: ["shell", "settings", "put", "global", "http_proxy", "localhost:\(port)"], timeout: .seconds(10))
    }

    /// Removes the proxy and the tunnel. Safe to call when nothing is set.
    public func clear(port: Int?) async {
        _ = try? await adb.run(serial: serial, arguments: ["shell", "settings", "put", "global", "http_proxy", ":0"], timeout: .seconds(10))
        _ = try? await adb.run(serial: serial, arguments: ["shell", "settings", "delete", "global", "http_proxy"], timeout: .seconds(10))
        if let port {
            _ = try? await adb.run(serial: serial, arguments: ["reverse", "--remove", "tcp:\(port)"], timeout: .seconds(10))
        }
    }

    /// The proxy currently configured on the phone, or nil when none is set.
    public func currentProxy() async -> String? {
        guard let result = try? await adb.run(serial: serial, arguments: ["shell", "settings", "get", "global", "http_proxy"], timeout: .seconds(10)) else { return nil }
        let value = String(decoding: result.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return (value.isEmpty || value == "null" || value == ":0") ? nil : value
    }
}
