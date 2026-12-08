import XCTest
@testable import AndroidMonitorCore

/// Runs against a real phone, only when `MIRRA_REAL_SERIAL` (and optionally `MIRRA_ADB`) are set:
///   MIRRA_REAL_SERIAL=XXXX swift test --filter RealDeviceTests
/// Every test restores what it changes.
final class RealDeviceTests: XCTestCase {
    private func device() throws -> (ADBClient, String) {
        guard let serial = ProcessInfo.processInfo.environment["MIRRA_REAL_SERIAL"] else { throw XCTSkip("set MIRRA_REAL_SERIAL to run against a device") }
        let adb = ProcessInfo.processInfo.environment["MIRRA_ADB"] ?? "/Applications/Mirra.app/Contents/Resources/adb"
        return (ADBClient(adbURL: URL(fileURLWithPath: adb)), serial)
    }

    func testScenarioAppliesAndRevertsExactly() async throws {
        let (adb, serial) = try device()
        let service = ScenarioService(adb: adb, serial: serial)
        let before = await service.snapshot()
        try await service.apply(DeviceScenario(name: "t", fontScale: 1.3, darkMode: true, animationScale: 0.5))
        let during = await service.snapshot()
        XCTAssertEqual(during.fontScale, 1.3)
        XCTAssertTrue(during.darkMode)
        XCTAssertEqual(during.animationScale, 0.5)
        await service.restore(before)
        let after = await service.snapshot()
        XCTAssertEqual(after, before)
    }

    func testMatrixCapturesPNGsAndRestores() async throws {
        let (adb, serial) = try device()
        let service = ScenarioService(adb: adb, serial: serial)
        let before = await service.snapshot()
        let cells = ScreenshotMatrix.cells(dark: [false, true], fontScales: [1.0])
        let shots = try await ScreenshotMatrixService(adb: adb, serial: serial).run(cells, settle: .milliseconds(1_200))
        XCTAssertEqual(shots.count, 2)
        for shot in shots { XCTAssertEqual(Array(shot.png.prefix(4)), [0x89, 0x50, 0x4E, 0x47], "not a PNG") }
        XCTAssertNotEqual(shots[0].png, shots[1].png, "light and dark should look different")
        let after = await service.snapshot()
        XCTAssertEqual(after, before)
    }

    func testDeviceStateTogglesRoundTrip() async throws {
        let (adb, serial) = try device()
        let state = DeviceStateService(adb: adb, serial: serial)
        let was = await state.isOn(.showTouches)
        try await state.set(.showTouches, enabled: !was)
        let flipped = await state.isOn(.showTouches)
        XCTAssertEqual(flipped, !was)
        try await state.set(.showTouches, enabled: was)
        let back = await state.isOn(.showTouches)
        XCTAssertEqual(back, was)
        await state.exitDoze()
    }

    func testUIDumpParsesAndAuditRuns() async throws {
        let (adb, serial) = try device()
        let ui = UIInspectorService(adb: adb, serial: serial)
        let roots = try await ui.dump()
        XCTAssertFalse(roots.isEmpty, "phone locked or screen secure?")
        let density = await ui.density()
        XCTAssertGreaterThan(density, 100)
        _ = AccessibilityAudit.run(roots, density: density)
    }
}

extension RealDeviceTests {
    func testPerformanceSampleAndColdStartOnSettingsApp() async throws {
        let (adb, serial) = try device()
        let perf = PerformanceService(adb: adb, serial: serial)
        let sample = try await perf.sample(package: "com.android.settings", id: 1)
        XCTAssertNotNil(sample.pssMB, "memory should parse")
        XCTAssertNotNil(sample.batteryTempC, "battery temperature should parse")
        let launch = try await perf.coldStart(package: "com.android.settings")
        XCTAssertGreaterThan(launch.totalMs, 0)
        print("PERF cold start: \(launch.totalMs) ms (\(launch.kind.rawValue)); pss=\(String(format: "%.0f", sample.pssMB ?? 0)) MB cpu=\(sample.cpuPercent.map { String(format: "%.0f", $0) } ?? "-")% temp=\(sample.batteryTempC ?? 0)")
    }
}

extension RealDeviceTests {
    func testTimelineCapturesInjectedWarningWithPhoneClock() async throws {
        let (adb, serial) = try device()
        let started = Date()
        _ = try await adb.run(serial: serial, arguments: ["shell", "log", "-p", "w", "-t", "MirraTest", "timeline probe"], timeout: .seconds(10))
        try await Task.sleep(for: .milliseconds(500))
        // Dump the recent buffer in the same `-v epoch` format the live stream uses.
        let dump = try await adb.run(serial: serial, arguments: ["logcat", "-d", "-v", "epoch", "-s", "MirraTest:W"], timeout: .seconds(15))
        var timeline = SessionTimeline(startedAt: started)
        for line in String(decoding: dump.stdout, as: UTF8.self).components(separatedBy: "\n") {
            if let entry = LogcatParser.entry(line.trimmingCharacters(in: .whitespacesAndNewlines)) { timeline.log(entry) }
        }
        let hit = try XCTUnwrap(timeline.entries.last, "warning never reached the timeline — phone clock vs Mac clock?")
        XCTAssertEqual(hit.kind, .logWarning)
        XCTAssertTrue(hit.title.contains("timeline probe"))
        XCTAssertLessThan(abs(hit.offset), 5, "phone and Mac clocks disagree")
    }
}

extension RealDeviceTests {
    func testFanOutCommandIsAcceptedByARealDevice() async throws {
        let (adb, serial) = try device()
        let sizeOut = try await adb.run(serial: serial, arguments: ["shell", "wm", "size"], timeout: .seconds(10))
        let (w, h) = try XCTUnwrap(InputFanOut.parseSize(String(decoding: sizeOut.stdout, as: UTF8.self)))
        XCTAssertGreaterThan(w * h, 0)
        // KEYCODE_WAKEUP is harmless; this proves the argument shape is valid for `input`.
        let args = InputFanOut.command(for: .keys([224]), on: FanOutTarget(serial: serial, width: w, height: h))
        let result = try await adb.run(serial: serial, arguments: args, timeout: .seconds(10))
        XCTAssertEqual(result.exitCode, 0)
        // And a tap/swipe command at least has the right number of arguments for the real screen.
        XCTAssertEqual(InputFanOut.command(for: .tap(x: 0.5, y: 0.5), on: FanOutTarget(serial: serial, width: w, height: h)).count, 5)
    }
}
