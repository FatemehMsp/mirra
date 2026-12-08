import XCTest
@testable import AndroidMonitorCore

final class FaultRuleTests: XCTestCase {
    func testPatterns() {
        let plain = FaultRule(pattern: "pay.example.com", action: .block)
        XCTAssertTrue(plain.matches(host: "pay.example.com"))
        XCTAssertTrue(plain.matches(host: "API.PAY.example.com"))
        XCTAssertFalse(plain.matches(host: "notpay.example.com"))
        let wild = FaultRule(pattern: "*.example.com", action: .block)
        XCTAssertTrue(wild.matches(host: "a.example.com"))
        XCTAssertFalse(wild.matches(host: "example.com"))
        XCTAssertTrue(FaultRule(pattern: "*", action: .status(500)).matches(host: "anything"))
        XCTAssertFalse(FaultRule(pattern: "", action: .block).matches(host: "x"))
    }

    func testFirstMatchWins() {
        let rules = [FaultRule(pattern: "a.com", action: .status(503)), FaultRule(pattern: "*", action: .block)]
        XCTAssertEqual(FaultRule.firstMatch(rules, host: "a.com")?.action, .status(503))
        XCTAssertEqual(FaultRule.firstMatch(rules, host: "b.com")?.action, .block)
        XCTAssertNil(FaultRule.firstMatch([], host: "b.com"))
    }
}

final class NetworkScenarioTests: XCTestCase {
    private let scenario = NetworkScenario(name: "t", steps: [
        .init(profile: .good4G, seconds: 10), .init(profile: .offlineProfile, seconds: 5)])

    func testStepsFollowElapsedTime() {
        XCTAssertEqual(scenario.step(at: 0)?.index, 0)
        XCTAssertEqual(scenario.step(at: 9.9)?.index, 0)
        XCTAssertEqual(scenario.step(at: 10)?.index, 1)
        XCTAssertEqual(scenario.step(at: 14.9)?.index, 1)
    }

    func testEndsWhenNotLooping() {
        XCTAssertNil(scenario.step(at: 15))
        XCTAssertNil(scenario.step(at: -1))
    }

    func testLoopsWrapAround() {
        var looping = scenario; looping.loops = true
        XCTAssertEqual(looping.step(at: 15)?.index, 0)
        XCTAssertEqual(looping.step(at: 26)?.index, 1)
    }

    func testEmptyScenarioHasNoStep() {
        XCTAssertNil(NetworkScenario(name: "e", steps: []).step(at: 1))
        XCTAssertEqual(NetworkScenario(name: "e", steps: []).totalSeconds, 0)
    }

    func testPresetsAreUsable() {
        for preset in NetworkScenario.presets { XCTAssertGreaterThan(preset.totalSeconds, 0); XCTAssertNotNil(preset.step(at: 0)) }
        XCTAssertEqual(Set(NetworkScenario.presets.map(\.name)).count, NetworkScenario.presets.count)
    }

    func testRulesAndScenariosSurviveCodableRoundTrip() throws {
        let data = try JSONEncoder().encode(NetworkScenario.presets[1])
        XCTAssertEqual(try JSONDecoder().decode(NetworkScenario.self, from: data), NetworkScenario.presets[1])
        let rule = FaultRule(pattern: "x.com", action: .status(502))
        XCTAssertEqual(try JSONDecoder().decode(FaultRule.self, from: JSONEncoder().encode(rule)), rule)
    }
}
