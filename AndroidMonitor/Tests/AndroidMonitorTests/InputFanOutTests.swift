import XCTest
@testable import AndroidMonitorCore

final class InputFanOutTests: XCTestCase {
    private let big = FanOutTarget(serial: "A", width: 1080, height: 2400)
    private let small = FanOutTarget(serial: "B", width: 720, height: 1280)

    func testTapScalesToEachScreen() {
        XCTAssertEqual(InputFanOut.command(for: .tap(x: 0.5, y: 0.5), on: big), ["shell", "input", "tap", "540", "1200"])
        XCTAssertEqual(InputFanOut.command(for: .tap(x: 0.5, y: 0.5), on: small), ["shell", "input", "tap", "360", "640"])
    }

    func testCornersStayInsideTheScreen() {
        XCTAssertEqual(InputFanOut.command(for: .tap(x: 1, y: 1), on: small), ["shell", "input", "tap", "719", "1279"])
        XCTAssertEqual(InputFanOut.command(for: .tap(x: -0.4, y: 3), on: small), ["shell", "input", "tap", "0", "1279"])
    }

    func testSwipeKeepsDirectionAndClampsDuration() {
        let c = InputFanOut.command(for: .swipe(x1: 0.5, y1: 0.8, x2: 0.5, y2: 0.2, durationMs: 5), on: small)
        XCTAssertEqual(c, ["shell", "input", "swipe", "360", "1023", "360", "256", "50"])
        XCTAssertEqual(InputFanOut.command(for: .swipe(x1: 0, y1: 0, x2: 1, y2: 1, durationMs: 99_999), on: big).last, "2000")
    }

    func testKeysDropOutOfRangeCodes() {
        XCTAssertEqual(InputFanOut.command(for: .keys([4, 3, 99_999, -1]), on: big), ["shell", "input", "keyevent", "4", "3"])
    }

    func testSizeParsing() {
        XCTAssertTrue(InputFanOut.parseSize("Physical size: 1080x2400")! == (1080, 2400))
        XCTAssertTrue(InputFanOut.parseSize("Physical size: 1080x2400\nOverride size: 720x1600")! == (720, 1600))
        XCTAssertNil(InputFanOut.parseSize("error"))
    }
}
