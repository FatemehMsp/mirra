import XCTest
@testable import AndroidMonitorCore

final class SessionTimelineTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000)
    private func log(_ t: TimeInterval, _ p: LogPriority, _ tag: String = "App", _ msg: String = "boom") -> LogcatEntry {
        LogcatEntry(timestamp: 1_000 + t, pid: 7, tid: 7, priority: p, tag: tag, message: msg)
    }

    func testKeepsWarningsAndAboveOnly() {
        var tl = SessionTimeline(startedAt: t0)
        XCTAssertFalse(tl.log(log(1, .info)))
        XCTAssertFalse(tl.log(log(1, .debug)))
        XCTAssertTrue(tl.log(log(1, .warning)))
        XCTAssertTrue(tl.log(log(2, .error)))
        XCTAssertEqual(tl.entries.map(\.kind), [.logWarning, .logError])
    }

    func testIgnoresBacklogAndNoisyTags() {
        var tl = SessionTimeline(startedAt: t0)
        XCTAssertFalse(tl.log(log(-30, .error)), "older than the session")
        XCTAssertFalse(tl.log(log(1, .error, "chatty")))
    }

    func testOffsetsAreRelativeAndSorted() {
        var tl = SessionTimeline(startedAt: t0)
        tl.mark("second", at: t0.addingTimeInterval(8))
        tl.mark("first", at: t0.addingTimeInterval(3.5))
        XCTAssertEqual(tl.sorted.map(\.title), ["first", "second"])
        XCTAssertEqual(tl.sorted[0].offset, 3.5, accuracy: 0.001)
    }

    func testNetworkFaultsAreFlagged() {
        var tl = SessionTimeline(startedAt: t0)
        tl.network(NetworkEvent(id: 1, startedAt: t0.addingTimeInterval(1), host: "api.x.com", port: 80, isTunnel: false, method: "GET", path: "/a", bytesDown: 2048, duration: 0.4, outcome: .ok))
        tl.network(NetworkEvent(id: 2, startedAt: t0.addingTimeInterval(2), host: "api.x.com", port: 80, isTunnel: false, method: "GET", path: "/b", outcome: .injected(503)))
        XCTAssertEqual(tl.entries.map(\.kind), [.network, .networkFault])
        XCTAssertTrue(tl.entries[1].detail.contains("injected 503"))
    }

    func testCapPreventsUnboundedGrowth() {
        var tl = SessionTimeline(startedAt: t0)
        for i in 0..<(SessionTimeline.maxEntries + 50) { tl.mark("m\(i)") }
        XCTAssertEqual(tl.entries.count, SessionTimeline.maxEntries)
    }

    func testClockFormat() {
        XCTAssertEqual(SessionTimeline.clock(0), "00:00.0")
        XCTAssertEqual(SessionTimeline.clock(75.34), "01:15.3")
    }
}

final class TimelineReportTests: XCTestCase {
    private func sample() -> SessionTimeline {
        var tl = SessionTimeline(startedAt: Date(timeIntervalSince1970: 0))
        tl.mark("Opened <checkout>", at: Date(timeIntervalSince1970: 2))
        tl.crash("FATAL EXCEPTION", detail: "NullPointerException", at: Date(timeIntervalSince1970: 9))
        tl.network(NetworkEvent(id: 1, startedAt: Date(timeIntervalSince1970: 5), host: "pay.corp.com", port: 443, isTunnel: true, method: "CONNECT", outcome: .blocked))
        return tl
    }

    func testHTMLEscapesAndLinksVideo() {
        let html = TimelineReport.html(sample(), title: "Bug <1>", videoFile: "session.mp4")
        XCTAssertTrue(html.contains("Opened &lt;checkout&gt;"))
        XCTAssertTrue(html.contains("Bug &lt;1&gt;"))
        XCTAssertTrue(html.contains("<video id=\"v\" src=\"session.mp4\""))
        XCTAssertTrue(html.contains("data-t=\"9.00\""))
        XCTAssertFalse(html.contains("<checkout>"))
        XCTAssertTrue(html.contains("1 crash · 1 network fault · 1 mark"))
    }

    func testRowsAreInTimeOrder() {
        let html = TimelineReport.html(sample(), title: "t")
        let a = html.range(of: "data-t=\"2.00\"")!.lowerBound, b = html.range(of: "data-t=\"5.00\"")!.lowerBound, c = html.range(of: "data-t=\"9.00\"")!.lowerBound
        XCTAssertTrue(a < b && b < c)
    }

    func testNoVideoMeansNoPlayer() {
        XCTAssertFalse(TimelineReport.html(sample(), title: "t").contains("<video"))
    }

    func testPrivacyRedactsHostsButNotMarks() {
        let html = TimelineReport.html(sample(), title: "t", privacy: true)
        XCTAssertFalse(html.contains("pay.corp.com"))
        XCTAssertTrue(html.contains("CONNECT host-"))
        let redacted = PrivacyText.redactHosts("see www.google.com and secret.example.org")
        XCTAssertFalse(redacted.contains("google"), "every hostname is hidden in a shareable report")
        XCTAssertFalse(redacted.contains("secret.example.org"))
        XCTAssertTrue(redacted.hasPrefix("see host-"))
        XCTAssertEqual(PrivacyText.redactHosts("a.b.com"), PrivacyText.redactHosts("a.b.com"), "stable")
    }
}
