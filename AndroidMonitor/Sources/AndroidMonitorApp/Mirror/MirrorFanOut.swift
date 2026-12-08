import Foundation

/// Replays input made on the active phone's mirror onto every other connected phone,
/// for compatibility testing across screen sizes. Text typing is not mirrored.
@MainActor
final class MirrorFanOut: ObservableObject {
    static let shared = MirrorFanOut()

    @Published private(set) var enabled = false
    @Published private(set) var targets: [FanOutTarget] = []
    @Published private(set) var status = ""
    private var source: String?
    private var refreshedAt = Date.distantPast

    func toggle(source: String) {
        if enabled { enabled = false; targets = []; status = ""; return }
        self.source = source
        enabled = true
        refreshTargets()
    }

    func refreshTargets() {
        guard enabled, let source else { return }
        refreshedAt = Date()
        Task {
            let adb = ADBClient(adbURL: AppADB.url)
            let others = ((try? await adb.devices()) ?? []).filter { $0.state == .device && $0.serial != source }
            var found: [FanOutTarget] = []
            for device in others {
                let out = (try? await adb.run(serial: device.serial, arguments: ["shell", "wm", "size"], timeout: .seconds(5))).map { String(decoding: $0.stdout, as: UTF8.self) } ?? ""
                if let (w, h) = InputFanOut.parseSize(out) { found.append(FanOutTarget(serial: device.serial, width: w, height: h)) }
            }
            targets = found
            status = found.isEmpty ? "No other phone connected" : "Mirroring input to \(found.count) other phone\(found.count == 1 ? "" : "s")"
        }
    }

    /// Called by the mirror and the key buttons of `serial`; does nothing unless that phone is the source.
    func send(_ action: FanOutAction, from serial: String) {
        guard enabled, serial == source else { return }
        if Date().timeIntervalSince(refreshedAt) > 15 { refreshTargets() }
        let adb = ADBClient(adbURL: AppADB.url)
        for target in targets {
            let args = InputFanOut.command(for: action, on: target)
            Task.detached { _ = try? await adb.run(serial: target.serial, arguments: args, timeout: .seconds(5)) }
        }
    }
}
