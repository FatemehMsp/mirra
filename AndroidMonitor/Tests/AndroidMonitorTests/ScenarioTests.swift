import XCTest
@testable import AndroidMonitorCore

/// A tiny stateful phone: remembers `settings put`, `wm density` and `cmd uimode night`.
actor FakePhoneADB: ADBServing {
    var store: [String: String] = ["system/font_scale": "1.1", "global/window_animation_scale": "1.0",
                                   "global/transition_animation_scale": "1.0", "global/animator_duration_scale": "1.0",
                                   "global/debug.force_rtl": "0"]
    var night = false
    var densityOverride: Int?
    var screencaps = 0
    var launched: [String] = []

    func devices() async throws -> [AndroidDevice] { [] }
    nonisolated func trackDevices() -> AsyncThrowingStream<[AndroidDevice], Error> { AsyncThrowingStream { $0.finish() } }
    nonisolated func stream(serial: String, arguments: [String]) -> AsyncThrowingStream<Data, Error> { AsyncThrowingStream { $0.finish() } }

    func run(serial: String, arguments a: [String], timeout: Duration) async throws -> CommandResult {
        var out = ""
        if a.first == "exec-out", a.contains("screencap") { screencaps += 1; return CommandResult(stdout: Data([0x89, 0x50]), stderr: Data(), exitCode: 0) }
        let s = Array(a.dropFirst()) // drop "shell"
        switch s.first {
        case "settings" where s.count >= 4 && s[1] == "get": out = store["\(s[2])/\(s[3])"] ?? "null"
        case "settings" where s.count >= 5 && s[1] == "put": store["\(s[2])/\(s[3])"] = s[4]
        case "cmd" where s.count >= 3 && s[1] == "uimode":
            if s.count == 3 { out = "Night mode: \(night ? "yes" : "no")" } else { night = s[3] == "yes" }
        case "wm" where s.count >= 2 && s[1] == "density":
            if s.count == 2 { out = "Physical density: 420\n" + (densityOverride.map { "Override density: \($0)\n" } ?? "") }
            else if s[2] == "reset" { densityOverride = nil } else { densityOverride = Int(s[2]) }
        case "monkey": if let i = s.firstIndex(of: "-p") { launched.append(s[i + 1]) }
        default: break
        }
        return CommandResult(stdout: Data(out.utf8), stderr: Data(), exitCode: 0)
    }
}

final class ScenarioServiceTests: XCTestCase {
    func testApplyThenRestoreReturnsExactOriginalState() async throws {
        let phone = FakePhoneADB()
        let service = ScenarioService(adb: phone, serial: "S")
        let before = await service.snapshot()
        XCTAssertEqual(before, DeviceSettingsSnapshot(fontScale: 1.1, animationScale: 1.0, darkMode: false, densityOverride: nil))

        try await service.apply(DeviceScenario(name: "x", fontScale: 1.6, densityDPI: 540, darkMode: true, animationScale: 0, forceRTL: true))
        let during = await service.snapshot()
        XCTAssertEqual(during, DeviceSettingsSnapshot(fontScale: 1.6, animationScale: 0, darkMode: true, densityOverride: 540))
        let rtl = await phone.store["global/debug.force_rtl"]
        XCTAssertEqual(rtl, "1")

        await service.restore(before)
        let after = await service.snapshot()
        XCTAssertEqual(after, before)
        let rtlAfter = await phone.store["global/debug.force_rtl"]
        XCTAssertEqual(rtlAfter, "0")
    }

    func testScenarioOnlyTouchesWhatItSets() async throws {
        let phone = FakePhoneADB()
        try await ScenarioService(adb: phone, serial: "S").apply(DeviceScenario(name: "dark only", darkMode: true))
        let font = await phone.store["system/font_scale"]
        let night = await phone.night
        XCTAssertEqual(font, "1.1")
        XCTAssertTrue(night)
    }

    func testLaunchRejectsUnsafePackage() async {
        let service = ScenarioService(adb: FakePhoneADB(), serial: "S")
        do { try await service.apply(DeviceScenario(name: "x", launchPackage: "a.b; reboot")); XCTFail("expected error") } catch {}
    }

    func testPresetsAreWellFormed() {
        XCTAssertEqual(Set(DeviceScenario.presets.map(\.name)).count, DeviceScenario.presets.count)
    }
}

final class ScreenshotMatrixTests: XCTestCase {
    func testCellsAreTheCrossProduct() {
        let cells = ScreenshotMatrix.cells(dark: [false, true], fontScales: [1.0, 1.3])
        XCTAssertEqual(cells.count, 4)
        XCTAssertEqual(Set(cells.map(\.fileSuffix)).count, 4)
        XCTAssertEqual(cells[1].fileSuffix, "light-font130")
    }

    func testRunCapturesEveryCellAndRestoresSettings() async throws {
        let phone = FakePhoneADB()
        let cells = ScreenshotMatrix.cells(dark: [false, true], fontScales: [0.85, 1.3])
        let shots = try await ScreenshotMatrixService(adb: phone, serial: "S").run(cells, settle: .milliseconds(1))
        XCTAssertEqual(shots.count, 4)
        let caps = await phone.screencaps
        XCTAssertEqual(caps, 4)
        let state = await ScenarioService(adb: phone, serial: "S").snapshot()
        XCTAssertEqual(state.fontScale, 1.1)
        XCTAssertFalse(state.darkMode)
    }

    func testRestoreHappensWhenCancelled() async {
        let phone = FakePhoneADB()
        let task = Task { try await ScreenshotMatrixService(adb: phone, serial: "S").run(ScreenshotMatrix.cells(), settle: .seconds(5)) }
        try? await Task.sleep(for: .milliseconds(150))
        task.cancel()
        _ = try? await task.value
        let state = await ScenarioService(adb: phone, serial: "S").snapshot()
        XCTAssertEqual(state.fontScale, 1.1)
        XCTAssertFalse(state.darkMode)
    }
}
