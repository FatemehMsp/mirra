import Foundation

public struct PerformanceSample: Sendable, Equatable, Identifiable {
    public let id: Int
    public let time: Date
    public var pssMB: Double?
    public var cpuPercent: Double?
    public var jankPercent: Double?
    public var p90Ms: Double?
    public var batteryTempC: Double?
}

public struct LaunchResult: Sendable, Equatable {
    public enum Kind: String, Sendable { case cold = "COLD", warm = "WARM", hot = "HOT", unknown = "UNKNOWN" }
    public var kind: Kind
    public var totalMs: Int
    public var waitMs: Int
}

public enum PerformanceParser {
    /// `TOTAL PSS:   100823` (kB) → MB.
    public static func pssMB(_ meminfo: String) -> Double? {
        guard let range = meminfo.range(of: #"TOTAL PSS:\s+(\d+)"#, options: .regularExpression) else { return nil }
        return meminfo[range].split(whereSeparator: { !$0.isNumber }).last.flatMap { Double($0) }.map { $0 / 1024 }
    }

    /// The first `  21% 24104/com.pkg: ...` line for exactly this package (not `com.pkg.other`).
    public static func cpuPercent(_ cpuinfo: String, package: String) -> Double? {
        for line in cpuinfo.split(separator: "\n") where line.contains("/\(package):") {
            if let percent = line.split(separator: "%").first.flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) }) { return percent }
        }
        return nil
    }

    /// (janky %, 90th percentile ms) from `dumpsys gfxinfo`.
    public static func frames(_ gfxinfo: String) -> (jankPercent: Double, p90Ms: Double)? {
        guard let total = value(#"Total frames rendered:\s+(\d+)"#, in: gfxinfo), total > 0 else { return nil }
        let jank = value(#"Janky frames:\s+(\d+)"#, in: gfxinfo) ?? 0
        let p90 = value(#"90th percentile:\s+(\d+)ms"#, in: gfxinfo) ?? 0
        return (jank / total * 100, p90)
    }

    /// Battery temperature is reported in tenths of °C.
    public static func batteryTempC(_ battery: String) -> Double? {
        value(#"temperature:\s+(\d+)"#, in: battery).map { $0 / 10 }
    }

    /// `am start -W` output. Prefers `TotalTime`; falls back to `ThisTime` on older builds.
    public static func launch(_ output: String) -> LaunchResult? {
        guard let total = value(#"TotalTime:\s+(\d+)"#, in: output) ?? value(#"ThisTime:\s+(\d+)"#, in: output) else { return nil }
        let kindText = output.range(of: #"LaunchState:\s+(\w+)"#, options: .regularExpression).map { String(output[$0].split(separator: " ").last ?? "") } ?? ""
        return LaunchResult(kind: LaunchResult.Kind(rawValue: kindText) ?? .unknown, totalMs: Int(total), waitMs: Int(value(#"WaitTime:\s+(\d+)"#, in: output) ?? 0))
    }

    private static func value(_ pattern: String, in text: String) -> Double? {
        guard let range = text.range(of: pattern, options: .regularExpression) else { return nil }
        return text[range].split(whereSeparator: { !$0.isNumber && $0 != "." }).last.flatMap { Double($0) }
    }
}

public struct PerformanceService: Sendable {
    private let adb: any ADBServing
    private let serial: String
    public init(adb: any ADBServing, serial: String) { self.adb = adb; self.serial = serial }

    public func sample(package: String, id: Int) async throws -> PerformanceSample {
        try DeviceStateService.validatePackage(package)
        async let mem = shell(["dumpsys", "meminfo", package])
        async let gfx = shell(["dumpsys", "gfxinfo", package])
        async let cpu = shell(["dumpsys", "cpuinfo"])
        async let battery = shell(["dumpsys", "battery"])
        let frames = PerformanceParser.frames(await gfx)
        return PerformanceSample(id: id, time: Date(), pssMB: PerformanceParser.pssMB(await mem),
                                 cpuPercent: PerformanceParser.cpuPercent(await cpu, package: package),
                                 jankPercent: frames?.jankPercent, p90Ms: frames?.p90Ms,
                                 batteryTempC: PerformanceParser.batteryTempC(await battery))
    }

    /// Cold-starts the app: force-stop, then `am start -W` its launcher activity.
    public func coldStart(package: String) async throws -> LaunchResult {
        try DeviceStateService.validatePackage(package)
        _ = try await shellRaw(["am", "force-stop", package])
        try await Task.sleep(for: .milliseconds(600))
        let resolved = try await shellRaw(["cmd", "package", "resolve-activity", "--brief", "-c", "android.intent.category.LAUNCHER", package])
        guard let component = resolved.split(separator: "\n").last.map(String.init), component.contains("/") else { throw PerformanceError.noLauncher }
        let output = try await shellRaw(["am", "start", "-W", "-n", component.trimmingCharacters(in: .whitespaces)])
        guard let result = PerformanceParser.launch(output) else { throw PerformanceError.noTiming }
        return result
    }

    /// Resets frame statistics so the next sample covers only what happens from now.
    public func resetFrames(package: String) async {
        guard (try? DeviceStateService.validatePackage(package)) != nil else { return }
        _ = try? await shellRaw(["dumpsys", "gfxinfo", package, "reset"])
    }

    public enum PerformanceError: Error, LocalizedError {
        case noLauncher, noTiming
        public var errorDescription: String? {
            switch self { case .noLauncher: return "This app has no launcher activity"; case .noTiming: return "The system returned no launch timing" }
        }
    }

    private func shell(_ args: [String]) async -> String { (try? await shellRaw(args)) ?? "" }
    private func shellRaw(_ args: [String]) async throws -> String {
        let result = try await adb.run(serial: serial, arguments: ["shell"] + args, timeout: .seconds(20))
        return String(decoding: result.stdout, as: UTF8.self)
    }
}
