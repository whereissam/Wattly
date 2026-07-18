import XCTest
@testable import USBKit

final class VendorDatabaseTests: XCTestCase {
    func testKnownVIDsResolveToNames() {
        let db = VendorDatabase()
        XCTAssertEqual(db.name(forVID: 0x04E8), "Samsung Electronics Co., Ltd")
        XCTAssertEqual(db.name(forVID: 0x2C01), "Dongguan Arin Electronics")
    }
    func testUnknownVIDReturnsNil() {
        XCTAssertNil(VendorDatabase().name(forVID: 0xFFFF))
    }
}
