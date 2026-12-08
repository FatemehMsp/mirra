import XCTest
@testable import AndroidMonitorCore

final class PerformanceParserTests: XCTestCase {
    func testMemory() {
        XCTAssertEqual(PerformanceParser.pssMB("   TOTAL PSS:   102400            TOTAL RSS:   174056")!, 100, accuracy: 0.01)
        XCTAssertNil(PerformanceParser.pssMB("No process found for: x"))
    }

    func testCPUMatchesExactPackageOnly() {
        let dump = """
          21% 24104/com.android.settings: 14% user + 6.4% kernel / faults: 14166 minor
          0.1% 15839/com.android.settings.intelligence: 0% user + 0% kernel
        60% TOTAL: 32% user
        """
        XCTAssertEqual(PerformanceParser.cpuPercent(dump, package: "com.android.settings"), 21)
        XCTAssertEqual(PerformanceParser.cpuPercent(dump, package: "com.android.settings.intelligence"), 0.1)
        XCTAssertNil(PerformanceParser.cpuPercent(dump, package: "com.missing"))
    }

    func testFrames() {
        let dump = "Total frames rendered: 286\nJanky frames: 143 (50.00%)\n90th percentile: 36ms\n95th percentile: 85ms"
        let f = PerformanceParser.frames(dump)
        XCTAssertEqual(f?.jankPercent ?? 0, 50, accuracy: 0.01)
        XCTAssertEqual(f?.p90Ms, 36)
        XCTAssertNil(PerformanceParser.frames("Total frames rendered: 0"))
        XCTAssertNil(PerformanceParser.frames("garbage"))
    }

    func testBatteryTemperatureIsTenths() {
        XCTAssertEqual(PerformanceParser.batteryTempC("  temperature: 383"), 38.3)
    }

    func testLaunch() {
        let out = "Status: ok\nLaunchState: COLD\nActivity: a/.B\nTotalTime: 812\nWaitTime: 830\nComplete"
        XCTAssertEqual(PerformanceParser.launch(out), LaunchResult(kind: .cold, totalMs: 812, waitMs: 830))
        XCTAssertEqual(PerformanceParser.launch("ThisTime: 40\n")?.totalMs, 40)
        XCTAssertNil(PerformanceParser.launch("Error: Activity class does not exist"))
    }
}

final class PerformanceServiceTests: XCTestCase {
    func testSampleRejectsUnsafePackage() async {
        do { _ = try await PerformanceService(adb: StateRecordingADB(), serial: "S").sample(package: "x; reboot", id: 1); XCTFail("expected error") } catch {}
    }

    func testColdStartForceStopsFirstAndUsesResolvedComponent() async throws {
        let adb = ScriptedADB(["cmd": "priority=0\ncom.demo/.MainActivity\n", "am-start": "LaunchState: COLD\nTotalTime: 500\nWaitTime: 520\n"])
        let result = try await PerformanceService(adb: adb, serial: "S").coldStart(package: "com.demo")
        XCTAssertEqual(result.totalMs, 500)
        let calls = await adb.calls
        XCTAssertEqual(calls.first, ["shell", "am", "force-stop", "com.demo"])
        XCTAssertTrue(calls.contains(["shell", "am", "start", "-W", "-n", "com.demo/.MainActivity"]))
    }
}

actor ScriptedADB: ADBServing {
    private(set) var calls: [[String]] = []
    private let replies: [String: String]
    init(_ replies: [String: String]) { self.replies = replies }
    func devices() async throws -> [AndroidDevice] { [] }
    nonisolated func trackDevices() -> AsyncThrowingStream<[AndroidDevice], Error> { AsyncThrowingStream { $0.finish() } }
    nonisolated func stream(serial: String, arguments: [String]) -> AsyncThrowingStream<Data, Error> { AsyncThrowingStream { $0.finish() } }
    func run(serial: String, arguments: [String], timeout: Duration) async throws -> CommandResult {
        calls.append(arguments)
        let key = arguments.count > 2 && arguments[1] == "am" && arguments[2] == "start" ? "am-start" : (arguments.dropFirst().first ?? "")
        return CommandResult(stdout: Data((replies[key] ?? "").utf8), stderr: Data(), exitCode: 0)
    }
}
