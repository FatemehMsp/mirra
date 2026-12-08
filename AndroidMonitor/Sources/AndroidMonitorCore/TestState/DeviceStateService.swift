import Foundation

/// Switches and simulated conditions QA uses to provoke hard-to-reach bugs: process death,
/// Doze, low battery, visual debugging aids, RTL, time zone and a full disk. Everything is
/// reversible; `resetAll()` puts the device back. Validated on Android 13 without root.
public struct DeviceStateService: Sendable {
    public enum Toggle: String, CaseIterable, Sendable, Identifiable {
        case dontKeepActivities, showTouches, pointerLocation, forceRTL, layoutBounds, overdraw
        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .dontKeepActivities: return "Don't keep activities"
            case .showTouches: return "Show touches"
            case .pointerLocation: return "Pointer location"
            case .forceRTL: return "Force RTL layout"
            case .layoutBounds: return "Show layout bounds"
            case .overdraw: return "Show GPU overdraw"
            }
        }

        public var detail: String {
            switch self {
            case .dontKeepActivities: return "Destroys every activity as you leave it — finds state-restoration bugs"
            case .showTouches: return "Draws a dot under each finger"
            case .pointerLocation: return "Overlay with touch coordinates"
            case .forceRTL: return "Mirrors layouts right-to-left, for Persian / Arabic checks"
            case .layoutBounds: return "Outlines every view"
            case .overdraw: return "Tints pixels by how many times they are drawn"
            }
        }

        /// (namespace, key, on, off) for `settings`, or the system property for `setprop`.
        fileprivate var storage: Storage {
            switch self {
            case .dontKeepActivities: return .setting("global", "always_finish_activities", "1", "0")
            case .showTouches: return .setting("system", "show_touches", "1", "0")
            case .pointerLocation: return .setting("system", "pointer_location", "1", "0")
            case .forceRTL: return .setting("global", "debug.force_rtl", "1", "0")
            case .layoutBounds: return .property("debug.layout", "true", "false")
            case .overdraw: return .property("debug.hwui.overdraw", "show", "false")
            }
        }
    }

    fileprivate enum Storage {
        case setting(String, String, String, String)
        case property(String, String, String)
    }

    public enum StateError: Error, LocalizedError, Equatable {
        case invalidValue(String)
        public var errorDescription: String? {
            if case .invalidValue(let what) = self { return "Invalid \(what)" }
            return nil
        }
    }

    public static let fillFile = "/sdcard/.mirra-fill.bin"

    private let adb: any ADBServing
    private let serial: String

    public init(adb: any ADBServing, serial: String) {
        self.adb = adb
        self.serial = serial
    }

    // MARK: - Toggles

    public func isOn(_ toggle: Toggle) async -> Bool {
        let output: String
        switch toggle.storage {
        case .setting(let namespace, let key, let on, _):
            output = (try? await shell(["settings", "get", namespace, key])) ?? ""
            return output == on
        case .property(let key, let on, _):
            output = (try? await shell(["getprop", key])) ?? ""
            return output == on
        }
    }

    public func set(_ toggle: Toggle, enabled: Bool) async throws {
        switch toggle.storage {
        case .setting(let namespace, let key, let on, let off):
            _ = try await shell(["settings", "put", namespace, key, enabled ? on : off])
        case .property(let key, let on, let off):
            _ = try await shell(["setprop", key, enabled ? on : off])
            // Running apps only re-read debug properties when poked (SYSPROPS_TRANSACTION).
            _ = try? await shell(["service", "call", "activity", "1599295570"])
        }
        if toggle == .forceRTL || toggle == .dontKeepActivities { _ = try? await shell(["input", "keyevent", "224"]) }
    }

    // MARK: - Battery

    public func setBattery(level: Int, charging: Bool) async throws {
        guard (0...100).contains(level) else { throw StateError.invalidValue("battery level") }
        _ = try await shell(["dumpsys", "battery", charging ? "set" : "unplug"] + (charging ? ["ac", "1"] : []))
        _ = try await shell(["dumpsys", "battery", "set", "level", String(level)])
    }

    public func resetBattery() async {
        _ = try? await shell(["dumpsys", "battery", "reset"])
    }

    // MARK: - Doze and process death

    /// Forces deep Doze (network and jobs paused) as if the phone sat idle for hours.
    public func enterDoze() async throws {
        _ = try await shell(["dumpsys", "battery", "unplug"])
        _ = try await shell(["dumpsys", "deviceidle", "force-idle"])
    }

    public func exitDoze() async {
        _ = try? await shell(["dumpsys", "deviceidle", "unforce"])
        _ = try? await shell(["dumpsys", "battery", "reset"])
    }

    /// Sends the app to the background, then kills its process the way the system does under
    /// memory pressure. Reopen it from recents to check state restoration.
    public func killInBackground(package: String) async throws {
        try Self.validatePackage(package)
        _ = try await shell(["input", "keyevent", "3"]) // HOME
        try await Task.sleep(for: .milliseconds(800))
        _ = try await shell(["am", "kill", package])
    }

    // MARK: - Time

    public func setTimeZone(_ id: String) async throws {
        guard Self.isValidTimeZone(id) else { throw StateError.invalidValue("time zone") }
        _ = try await shell(["cmd", "alarm", "set-timezone", id])
    }

    public func set24Hour(_ enabled: Bool) async throws {
        _ = try await shell(["settings", "put", "system", "time_12_24", enabled ? "24" : "12"])
    }

    // MARK: - Storage

    /// Fills `megabytes` of shared storage with a hidden file to see how apps behave on a full disk.
    public func fillStorage(megabytes: Int) async throws {
        guard (1...200_000).contains(megabytes) else { throw StateError.invalidValue("size") }
        _ = try await adb.run(serial: serial, arguments: ["shell", "dd", "if=/dev/zero", "of=\(Self.fillFile)", "bs=1048576", "count=\(megabytes)"], timeout: .seconds(600))
    }

    public func freeStorage() async {
        _ = try? await shell(["rm", "-f", Self.fillFile])
    }

    // MARK: - Reset

    /// Turns every toggle off and undoes battery, Doze and storage changes.
    public func resetAll() async {
        for toggle in Toggle.allCases { try? await set(toggle, enabled: false) }
        await resetBattery()
        await exitDoze()
        await freeStorage()
    }

    // MARK: - Validation and plumbing

    public static func validatePackage(_ package: String) throws {
        guard package.range(of: #"^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$"#, options: .regularExpression) != nil else {
            throw StateError.invalidValue("package name")
        }
    }

    public static func isValidTimeZone(_ id: String) -> Bool {
        id.range(of: #"^[A-Za-z]+(/[A-Za-z0-9_+\-]+){1,2}$"#, options: .regularExpression) != nil
    }

    @discardableResult
    private func shell(_ arguments: [String]) async throws -> String {
        let result = try await adb.run(serial: serial, arguments: ["shell"] + arguments, timeout: .seconds(15))
        return String(decoding: result.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
