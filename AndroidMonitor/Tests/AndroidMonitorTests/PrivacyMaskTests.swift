import XCTest
@testable import AndroidMonitorCore

final class PrivacyMaskTests: XCTestCase {
    func testFileKeepsExtensionAndHidesName() {
        let masked = PrivacyMask.file("my_private_vpn.ovpn")
        XCTAssertTrue(masked.hasSuffix(".ovpn"))
        XCTAssertFalse(masked.lowercased().contains("private"))
        XCTAssertTrue(masked.hasPrefix("file-"))
    }

    func testMaskingIsDeterministicAndDistinct() {
        XCTAssertEqual(PrivacyMask.file("a.xml"), PrivacyMask.file("a.xml"))
        XCTAssertNotEqual(PrivacyMask.file("a.xml"), PrivacyMask.file("b.xml"))
    }

    func testStandardFoldersStayReadable() {
        XCTAssertEqual(PrivacyMask.file("DCIM", isDirectory: true), "DCIM")
        XCTAssertEqual(PrivacyMask.file("sdcard", isDirectory: true), "sdcard")
        XCTAssertTrue(PrivacyMask.file("Client Contracts", isDirectory: true).hasPrefix("folder-"))
    }

    func testSystemPackagesStayAndOthersAreHidden() {
        XCTAssertEqual(PrivacyMask.package("com.android.settings"), "com.android.settings")
        XCTAssertEqual(PrivacyMask.package("com.google.android.gm"), "com.google.android.gm")
        let hidden = PrivacyMask.package("com.mycompany.secretapp")
        XCTAssertFalse(hidden.contains("mycompany"))
        XCTAssertTrue(hidden.hasPrefix("com.example.app"))
    }

    func testAppLabelAndSerial() {
        XCTAssertEqual(PrivacyMask.appLabel("Settings", package: "com.android.settings"), "Settings")
        XCTAssertFalse(PrivacyMask.appLabel("Company Wallet", package: "com.corp.wallet").contains("Wallet"))
        XCTAssertEqual(PrivacyMask.serial("RZ8T50TKLRA"), "•••••••••RA")
        XCTAssertEqual(PrivacyMask.serial("ab"), "••••")
    }
}
