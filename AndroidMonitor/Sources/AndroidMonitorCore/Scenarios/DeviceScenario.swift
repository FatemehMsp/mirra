import Foundation

/// The device settings a scenario or the screenshot matrix changes, captured so they can be put back.
public struct DeviceSettingsSnapshot: Sendable, Equatable {
    public var fontScale: Double
    public var animationScale: Double
    public var darkMode: Bool
    /// Override density, or nil when the physical density is in use.
    public var densityOverride: Int?
}

/// A named bundle of conditions: "small phone, huge font, dark" — applied in one click and reverted exactly.
public struct DeviceScenario: Sendable, Equatable, Identifiable, Codable {
    public var name: String
    public var fontScale: Double?
    public var densityDPI: Int?
    public var darkMode: Bool?
    public var animationScale: Double?
    public var forceRTL: Bool?
    public var launchPackage: String?
    public var id: String { name }

    public init(name: String, fontScale: Double? = nil, densityDPI: Int? = nil, darkMode: Bool? = nil,
                animationScale: Double? = nil, forceRTL: Bool? = nil, launchPackage: String? = nil) {
        self.name = name; self.fontScale = fontScale; self.densityDPI = densityDPI; self.darkMode = darkMode
        self.animationScale = animationScale; self.forceRTL = forceRTL; self.launchPackage = launchPackage
    }

    public static let presets: [DeviceScenario] = [
        DeviceScenario(name: "Accessibility: huge text", fontScale: 1.6, densityDPI: nil, darkMode: nil),
        DeviceScenario(name: "Dark + large text", fontScale: 1.3, darkMode: true),
        DeviceScenario(name: "Small, dense screen", fontScale: 1.0, densityDPI: 540),
        DeviceScenario(name: "Persian (RTL) check", darkMode: false, forceRTL: true),
        DeviceScenario(name: "Reduced motion", animationScale: 0),
    ]
}

public struct ScenarioService: Sendable {
    private let adb: any ADBServing
    private let serial: String

    public init(adb: any ADBServing, serial: String) { self.adb = adb; self.serial = serial }

    private var settings: DeviceSettingsService { DeviceSettingsService(adb: adb, serial: serial) }
    private var actions: AppActionsService { AppActionsService(adb: adb, serial: serial) }
    private var state: DeviceStateService { DeviceStateService(adb: adb, serial: serial) }

    public func snapshot() async -> DeviceSettingsSnapshot {
        let font = Double(await shell(["settings", "get", "system", "font_scale"])) ?? 1.0
        let anim = Double(await shell(["settings", "get", "global", "window_animation_scale"])) ?? 1.0
        let night = await shell(["cmd", "uimode", "night"]).lowercased().contains("yes")
        let density = DensityParser.parseOverride(await shell(["wm", "density"]))
        return DeviceSettingsSnapshot(fontScale: font, animationScale: anim, darkMode: night, densityOverride: density)
    }

    public func restore(_ snapshot: DeviceSettingsSnapshot) async {
        try? await settings.setFontScale(snapshot.fontScale)
        try? await settings.setAnimationScale(snapshot.animationScale)
        try? await actions.setDarkMode(snapshot.darkMode)
        if let dpi = snapshot.densityOverride { try? await settings.setDensity(dpi) } else { try? await settings.resetDensity() }
        try? await state.set(.forceRTL, enabled: false)
    }

    public func apply(_ scenario: DeviceScenario) async throws {
        if let font = scenario.fontScale { try await settings.setFontScale(font) }
        if let dpi = scenario.densityDPI { try await settings.setDensity(dpi) }
        if let dark = scenario.darkMode { try await actions.setDarkMode(dark) }
        if let anim = scenario.animationScale { try await settings.setAnimationScale(anim) }
        if let rtl = scenario.forceRTL { try await state.set(.forceRTL, enabled: rtl) }
        if let package = scenario.launchPackage {
            try DeviceStateService.validatePackage(package)
            _ = try await adb.run(serial: serial, arguments: ["shell", "monkey", "-p", package, "-c", "android.intent.category.LAUNCHER", "1"], timeout: .seconds(15))
        }
    }

    private func shell(_ args: [String]) async -> String {
        guard let result = try? await adb.run(serial: serial, arguments: ["shell"] + args, timeout: .seconds(10)) else { return "" }
        return String(decoding: result.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Screenshot matrix

public struct MatrixCell: Sendable, Equatable, Identifiable {
    public let dark: Bool
    public let fontScale: Double
    public var id: String { label }
    public var label: String { "\(dark ? "dark" : "light") · \(String(format: "%.2g", fontScale))×" }
    public var fileSuffix: String { "\(dark ? "dark" : "light")-font\(Int((fontScale * 100).rounded()))" }
}

public enum ScreenshotMatrix {
    public static func cells(dark: [Bool] = [false, true], fontScales: [Double] = [0.85, 1.0, 1.3]) -> [MatrixCell] {
        dark.flatMap { d in fontScales.map { MatrixCell(dark: d, fontScale: $0) } }
    }
}

public struct ScreenshotMatrixService: Sendable {
    private let adb: any ADBServing
    private let serial: String

    public init(adb: any ADBServing, serial: String) { self.adb = adb; self.serial = serial }

    /// Captures the current screen under each combination, then restores the original settings
    /// (even if cancelled or a capture fails).
    public func run(_ cells: [MatrixCell], settle: Duration = .milliseconds(1_500),
                    progress: @Sendable (Int, Int) -> Void = { _, _ in }) async throws -> [(cell: MatrixCell, png: Data)] {
        let scenarios = ScenarioService(adb: adb, serial: serial)
        let original = await scenarios.snapshot()
        var shots: [(MatrixCell, Data)] = []
        do {
            for (index, cell) in cells.enumerated() {
                try Task.checkCancellation()
                progress(index, cells.count)
                try await scenarios.apply(DeviceScenario(name: cell.label, fontScale: cell.fontScale, darkMode: cell.dark))
                try await Task.sleep(for: settle)
                let result = try await adb.run(serial: serial, arguments: ["exec-out", "screencap", "-p"], timeout: .seconds(20))
                shots.append((cell, result.stdout))
            }
        } catch {
            await scenarios.restore(original)
            throw error
        }
        await scenarios.restore(original)
        progress(cells.count, cells.count)
        return shots
    }
}
