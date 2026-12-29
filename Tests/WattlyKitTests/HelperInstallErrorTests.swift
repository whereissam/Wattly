import XCTest
@testable import WattlyKit

final class HelperInstallErrorTests: XCTestCase {
    func testUnsignedBuildExplainsSigningRegardlessOfCode() {
        for code in [3, 4, 5, 99] {
            let msg = HelperInstallError.message(code: code, appIsTeamSigned: false)
            XCTAssertTrue(msg.contains("isn't code-signed"), "code \(code): \(msg)")
        }
    }

    func testSignedBuildMapsKnownCodes() {
        XCTAssertTrue(HelperInstallError.message(code: 4, appIsTeamSigned: true).contains("didn't authorize"))
        XCTAssertTrue(HelperInstallError.message(code: 3, appIsTeamSigned: true).contains("signature"))
        XCTAssertTrue(HelperInstallError.message(code: 9, appIsTeamSigned: true).contains("Login Items"))
    }

    func testUnknownCodeStillIncludesTheCode() {
        XCTAssertTrue(HelperInstallError.message(code: 42, appIsTeamSigned: true).contains("42"))
    }
}
