import XCTest
@testable import AndroidMonitorCore

final class DeviceStateServiceTests: XCTestCase {
    func testSettingToggleWritesSettingsKey() async throws {
        let adb = StateRecordingADB()
        try await DeviceStateService(adb: adb, serial: "S").set(.showTouches, enabled: true)
        let calls = await adb.calls
        XCTAssertEqual(calls.first, ["shell", "settings", "put", "system", "show_touches", "1"])
    }

    func testPropertyToggleSetsPropAndPokesApps() async throws {
        let adb = StateRecordingADB()
        try await DeviceStateService(adb: adb, serial: "S").set(.layoutBounds, enabled: true)
        let calls = await adb.calls
        XCTAssertEqual(calls[0], ["shell", "setprop", "debug.layout", "true"])
        XCTAssertTrue(calls.contains(["shell", "service", "call", "activity", "1599295570"]))
    }

    func testIsOnReadsValue() async {
        let on = await DeviceStateService(adb: StateRecordingADB(output: "1\n"), serial: "S").isOn(.dontKeepActivities)
        let off = await DeviceStateService(adb: StateRecordingADB(output: "0\n"), serial: "S").isOn(.dontKeepActivities)
        XCTAssertTrue(on)
        XCTAssertFalse(off)
    }

    func testBatteryValidatesAndUnplugs() async throws {
        let adb = StateRecordingADB()
        let service = DeviceStateService(adb: adb, serial: "S")
        try await service.setBattery(level: 5, charging: false)
        let calls = await adb.calls
        XCTAssertEqual(calls, [["shell", "dumpsys", "battery", "unplug"], ["shell", "dumpsys", "battery", "set", "level", "5"]])
        do { try await service.setBattery(level: 101, charging: false); XCTFail("expected error") }
        catch { XCTAssertEqual(error as? DeviceStateService.StateError, .invalidValue("battery level")) }
    }

    func testInputValidationBlocksShellInjection() {
        XCTAssertNoThrow(try DeviceStateService.validatePackage("com.example.app"))
        XCTAssertThrowsError(try DeviceStateService.validatePackage("com.example; rm -rf /sdcard"))
        XCTAssertThrowsError(try DeviceStateService.validatePackage("nodots"))
        XCTAssertTrue(DeviceStateService.isValidTimeZone("Asia/Tehran"))
        XCTAssertTrue(DeviceStateService.isValidTimeZone("America/Argentina/Buenos_Aires"))
        XCTAssertFalse(DeviceStateService.isValidTimeZone("Asia/Tehran; reboot"))
        XCTAssertFalse(DeviceStateService.isValidTimeZone("../etc"))
    }

    func testStorageFillBounds() async {
        let service = DeviceStateService(adb: StateRecordingADB(), serial: "S")
        do { try await service.fillStorage(megabytes: 0); XCTFail("expected error") } catch {}
        do { try await service.fillStorage(megabytes: 999_999); XCTFail("expected error") } catch {}
    }

    func testResetAllTurnsEverythingOffAndFreesStorage() async {
        let adb = StateRecordingADB()
        await DeviceStateService(adb: adb, serial: "S").resetAll()
        let calls = await adb.calls
        for toggle in DeviceStateService.Toggle.allCases { XCTAssertNotNil(toggle.title) }
        XCTAssertTrue(calls.contains(["shell", "dumpsys", "battery", "reset"]))
        XCTAssertTrue(calls.contains(["shell", "dumpsys", "deviceidle", "unforce"]))
        XCTAssertTrue(calls.contains(["shell", "rm", "-f", DeviceStateService.fillFile]))
        XCTAssertTrue(calls.contains(["shell", "settings", "put", "global", "always_finish_activities", "0"]))
    }
}

actor StateRecordingADB: ADBServing {
    private(set) var calls: [[String]] = []
    private let output: String
    init(output: String = "") { self.output = output }
    func devices() async throws -> [AndroidDevice] { [] }
    nonisolated func trackDevices() -> AsyncThrowingStream<[AndroidDevice], Error> { AsyncThrowingStream { $0.finish() } }
    func run(serial: String, arguments: [String], timeout: Duration) async throws -> CommandResult {
        calls.append(arguments)
        return CommandResult(stdout: Data(output.utf8), stderr: Data(), exitCode: 0)
    }
    nonisolated func stream(serial: String, arguments: [String]) -> AsyncThrowingStream<Data, Error> { AsyncThrowingStream { $0.finish() } }
}
