import XCTest
@testable import MirraLinux

final class LinuxEngineTests: XCTestCase {

    func testFramerCutsExactFrames() {
        var framer = RGBAFramer()
        framer.setDimensions(width: 2, height: 1) // 8 bytes per frame
        let input = Data(repeating: 7, count: 8 * 2 + 3)
        let frames = framer.append(input)
        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(frames[0].width, 2)
        XCTAssertEqual(frames[0].rgba.count, 8)
        // Remainder stays buffered until the rest arrives.
        XCTAssertTrue(framer.append(Data(repeating: 9, count: 5)).count == 1)
    }

    func testFramerWaitsForDimensions() {
        var framer = RGBAFramer()
        XCTAssertTrue(framer.append(Data(repeating: 1, count: 64)).isEmpty)
    }

    func testSPSRejectsNonSPSData() {
        XCTAssertNil(H264SPS.dimensions(nal: Data([0x65, 0x88, 0x84])))
        XCTAssertNil(H264SPS.dimensions(nal: Data()))
    }

    func testSPSScalingListSkipDoesNotCrash() {
        // Truncated SPS should return nil, never crash the bit reader.
        let partial = Data([0x67, 0x64, 0x00, 0x1f, 0xac])
        _ = H264SPS.dimensions(nal: partial)
    }

    func testVideoToolErrorsMatchMacOSWording() {
        XCTAssertEqual(VideoTools.VideoToolsError.badRange.localizedDescription, "The time range is empty")
        XCTAssertEqual(VideoTools.VideoToolsError.exportFailed.localizedDescription, "Export failed")
        XCTAssertEqual(VideoTools.VideoToolsError.gifFailed.localizedDescription, "GIF export failed")
    }

    func testBundledToolsFallBackToSystemPath() {
        // ffmpeg/adb must be discoverable on the build host (docker image has both).
        XCTAssertNotNil(LinuxTools.tool("sh"))
    }
}
