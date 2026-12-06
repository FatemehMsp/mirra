import XCTest
@testable import AndroidMonitorCore

final class TrafficShaperTests: XCTestCase {
    func testLatencyOnlyAddsFixedDelay() {
        var shaper = TrafficShaper(profile: NetworkProfile(name: "t", latencyMs: 200))
        XCTAssertEqual(shaper.delay(bytes: 10_000, direction: .downstream, now: 0), 0.2, accuracy: 0.0001)
    }

    func testBandwidthQueuesBackToBackChunks() {
        // 80 kbps = 10 kB/s: 10 kB takes 1 s, and a second chunk sent at once waits behind it.
        var shaper = TrafficShaper(profile: NetworkProfile(name: "t", downKbps: 80))
        XCTAssertEqual(shaper.delay(bytes: 10_000, direction: .downstream, now: 0), 1.0, accuracy: 0.0001)
        XCTAssertEqual(shaper.delay(bytes: 10_000, direction: .downstream, now: 0), 2.0, accuracy: 0.0001)
    }

    func testIdleLinkDoesNotCarryOldBacklog() {
        var shaper = TrafficShaper(profile: NetworkProfile(name: "t", downKbps: 80))
        _ = shaper.delay(bytes: 10_000, direction: .downstream, now: 0)
        XCTAssertEqual(shaper.delay(bytes: 10_000, direction: .downstream, now: 10), 1.0, accuracy: 0.0001)
    }

    func testDirectionsAreIndependent() {
        var shaper = TrafficShaper(profile: NetworkProfile(name: "t", downKbps: 80, upKbps: 800))
        _ = shaper.delay(bytes: 10_000, direction: .downstream, now: 0)
        XCTAssertEqual(shaper.delay(bytes: 10_000, direction: .upstream, now: 0), 0.1, accuracy: 0.0001)
    }

    func testFailureAndOffline() {
        let flaky = TrafficShaper(profile: NetworkProfile(name: "t", failurePercent: 20))
        XCTAssertTrue(flaky.shouldFail(roll: 19))
        XCTAssertFalse(flaky.shouldFail(roll: 20))
        XCTAssertTrue(TrafficShaper(profile: .offlineProfile).shouldFail(roll: 99))
    }

    func testPresetsHaveUniqueNames() {
        XCTAssertEqual(Set(NetworkProfile.presets.map(\.name)).count, NetworkProfile.presets.count)
    }
}

final class NetworkConditionServiceTests: XCTestCase {
    func testRouteSetsReverseTunnelAndProxy() async throws {
        let adb = RecordingNetworkADB()
        try await NetworkConditionService(adb: adb, serial: "S1").route(throughPort: 8899)
        let calls = await adb.calls
        XCTAssertEqual(calls[0], ["reverse", "tcp:8899", "tcp:8899"])
        XCTAssertEqual(calls[1], ["shell", "settings", "put", "global", "http_proxy", "localhost:8899"])
    }

    func testClearRemovesProxyAndTunnel() async {
        let adb = RecordingNetworkADB()
        await NetworkConditionService(adb: adb, serial: "S1").clear(port: 8899)
        let calls = await adb.calls
        XCTAssertTrue(calls.contains(["shell", "settings", "delete", "global", "http_proxy"]))
        XCTAssertTrue(calls.contains(["reverse", "--remove", "tcp:8899"]))
    }

    func testCurrentProxyTreatsEmptyAsNone() async {
        let adb = RecordingNetworkADB(output: "null\n")
        let none = await NetworkConditionService(adb: adb, serial: "S1").currentProxy()
        XCTAssertNil(none)
        let set = await NetworkConditionService(adb: RecordingNetworkADB(output: "localhost:8899\n"), serial: "S1").currentProxy()
        XCTAssertEqual(set, "localhost:8899")
    }
}

private actor RecordingNetworkADB: ADBServing {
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
