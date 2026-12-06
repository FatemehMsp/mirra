import XCTest
@testable import AndroidMonitorCore

final class UIHierarchyTests: XCTestCase {
    private let sample = """
    <?xml version='1.0' encoding='UTF-8' standalone='yes' ?>
    <hierarchy rotation="0">
      <node index="0" text="" resource-id="" class="android.widget.FrameLayout" package="com.demo" content-desc="" clickable="false" enabled="true" bounds="[0,0][1080,2340]">
        <node index="0" text="Sign in" resource-id="com.demo:id/login_button" class="android.widget.Button" package="com.demo" content-desc="" clickable="true" enabled="true" bounds="[100,200][500,300]" />
        <node index="1" text="" resource-id="com.demo:id/logo" class="android.widget.ImageView" package="com.demo" content-desc="App logo" clickable="false" enabled="false" bounds="[0,0][100,100]" />
      </node>
    </hierarchy>
    UI hierchary dumped to: /dev/tty
    """

    func testParsesTreeAndFields() {
        let roots = UIHierarchyParser.parse(sample)
        XCTAssertEqual(roots.count, 1)
        XCTAssertEqual(roots[0].children.count, 2)
        let button = roots[0].children[0]
        XCTAssertEqual(button.shortClass, "Button")
        XCTAssertEqual(button.shortId, "login_button")
        XCTAssertEqual(button.title, "Button “Sign in”")
        XCTAssertTrue(button.clickable)
        XCTAssertEqual(button.bounds, UIBounds(left: 100, top: 200, right: 500, bottom: 300))
        XCTAssertEqual(button.bounds?.centerX, 300)
        XCTAssertFalse(roots[0].children[1].enabled)
    }

    func testNodeIdsAreUnique() {
        func ids(_ n: UINode) -> [Int] { [n.id] + n.children.flatMap(ids) }
        let all = UIHierarchyParser.parse(sample).flatMap(ids)
        XCTAssertEqual(Set(all).count, all.count)
    }

    func testFilterKeepsAncestors() {
        let root = UIHierarchyParser.parse(sample)[0]
        let hit = root.filtered("login")
        XCTAssertEqual(hit?.children.count, 1)
        XCTAssertEqual(hit?.children.first?.shortId, "login_button")
        XCTAssertNil(root.filtered("nothing-matches"))
    }

    func testGarbageYieldsNoNodes() {
        XCTAssertEqual(UIHierarchyParser.parse("ERROR: null root node returned by UiTestAutomationBridge."), [])
        XCTAssertEqual(UIBounds.parse("garbage"), nil)
    }
}
