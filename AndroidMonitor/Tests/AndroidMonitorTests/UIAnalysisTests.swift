import XCTest
@testable import AndroidMonitorCore

final class UIAnalysisTests: XCTestCase {
    private func node(_ id: Int, cls: String = "android.widget.Button", rid: String = "", text: String = "", desc: String = "",
                      clickable: Bool = true, w: Int = 300, h: Int = 150, children: [UINode] = []) -> UINode {
        UINode(id: id, className: cls, resourceId: rid, text: text, contentDescription: desc, package: "p",
               bounds: UIBounds(left: 0, top: 0, right: w, bottom: h), clickable: clickable, enabled: true, children: children)
    }

    func testSelectorsPreferStableIds() {
        let n = node(1, rid: "com.demo:id/login_button", text: "Sign in")
        XCTAssertEqual(SelectorFormat.uiAutomator.selector(for: n), "new UiSelector().resourceId(\"com.demo:id/login_button\")")
        XCTAssertEqual(SelectorFormat.espresso.selector(for: n), "onView(withId(R.id.login_button))")
        XCTAssertEqual(SelectorFormat.compose.selector(for: n), "onNodeWithText(\"Sign in\")")
    }

    func testComposeTagAndFallbacksAndEscaping() {
        XCTAssertEqual(SelectorFormat.compose.selector(for: node(1, rid: "loginButton")), "onNodeWithTag(\"loginButton\")")
        XCTAssertEqual(SelectorFormat.espresso.selector(for: node(2, desc: "Say \"hi\"")), "onView(withContentDescription(\"Say \\\"hi\\\"\"))")
        XCTAssertNil(SelectorFormat.espresso.selector(for: node(3)))
    }

    func testAuditFlagsMissingLabelAndSmallTarget() {
        let bad = node(1, cls: "android.widget.ImageButton", rid: "p:id/x", w: 90, h: 90) // at 420 dpi = 34 dp
        let issues = AccessibilityAudit.run([bad], density: 420)
        XCTAssertEqual(Set(issues.map { $0.kind }), Set([AccessibilityIssue.Kind.missingLabel, .smallTarget]))
    }

    func testAuditAcceptsLabelledChildAndLargeTarget() {
        let label = node(2, cls: "android.widget.TextView", text: "Pay", clickable: false)
        let ok = node(1, w: 400, h: 200, children: [label])
        XCTAssertEqual(AccessibilityAudit.run([ok], density: 420), [])
    }

    func testAuditIgnoresNonClickableAndDisabled() {
        XCTAssertEqual(AccessibilityAudit.run([node(1, clickable: false, w: 10, h: 10)], density: 420), [])
    }

    func testDensityParsing() {
        XCTAssertEqual(DensityParser.parse("Physical density: 420\n"), 420)
        XCTAssertEqual(DensityParser.parse("Physical density: 420\nOverride density: 320\n"), 320)
        XCTAssertNil(DensityParser.parse("nonsense"))
    }
}
