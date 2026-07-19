import XCTest
@testable import USBKit

final class USBIdentityParserTests: XCTestCase {
    private func node(desc: String, vid: Int, pid: Int, vdos: [Any]? = nil, productType: String? = nil) -> [String: Any] {
        var meta: [String: Any] = ["Vendor ID": vid, "Product ID": pid]
        if let vdos { meta["VDOs"] = vdos }
        if let productType { meta["Product Type Description"] = productType }
        var n: [String: Any] = ["Description": desc, "Vendor ID": vid, "Product ID": pid, "Metadata": meta]
        if let productType { n["Product Type Description"] = productType }
        return n
    }
    func testGroupsCableAndDeviceByPort() {
        let nodes = [
            node(desc: "Port-USB-C@3/CC/SOP", vid: 1256, pid: 63049),
            node(desc: "Port-USB-C@3/CC/SOP'", vid: 11265, pid: 0,
                 vdos: [Data([0x18,0x00,0x2c,0x01])], productType: "Passive Cable"),
        ]
        let byPort = USBIdentityParser.parse(nodes)
        XCTAssertEqual(byPort[3]?.deviceVID, 1256)
        XCTAssertEqual(byPort[3]?.cableVID, 11265)
        XCTAssertEqual(byPort[3]?.cableProductType, "Passive Cable")
        // Confirmed against Fixtures/identity.txt: a Data VDO's bytes, taken
        // in the order the IORegistry prints them, decode as a little-endian
        // UInt32 — e.g. the real SOP node's <e804006c> LE-decodes to
        // 0x6c0004e8, whose low 16 bits (0x04e8 = 1256) match that node's
        // "Vendor ID". Data([0x18,0x00,0x2c,0x01]) LE-decodes to 0x012c0018.
        XCTAssertEqual(byPort[3]?.cableVDO, 0x012c0018)
    }

    func testDeviceOnlyPortHasNoCableFields() {
        let nodes = [
            node(desc: "Port-USB-C@1/CC/SOP", vid: 1256, pid: 63049),
        ]
        let byPort = USBIdentityParser.parse(nodes)
        XCTAssertEqual(byPort[1]?.deviceVID, 1256)
        XCTAssertEqual(byPort[1]?.devicePID, 63049)
        XCTAssertNil(byPort[1]?.cableVID)
        XCTAssertNil(byPort[1]?.cableVDO)
    }

    func testMalformedNodesAreSkippedNotCrashed() {
        let nodes: [[String: Any]] = [
            ["Description": "no-at-sign/CC/SOP"],
            ["Description": "Port-USB-C@2/CC/SOP'"], // no Metadata at all
            [:], // completely empty
        ]
        let byPort = USBIdentityParser.parse(nodes)
        XCTAssertNil(byPort[2]?.cableVID)
        XCTAssertNil(byPort[2]?.cableVDO)
    }

    func testNSNumberVDOIsAccepted() {
        let nodes = [
            node(desc: "Port-USB-C@5/CC/SOP'", vid: 11265, pid: 0,
                 vdos: [NSNumber(value: UInt32(0x0008_2042))], productType: "Passive Cable"),
        ]
        let byPort = USBIdentityParser.parse(nodes)
        XCTAssertEqual(byPort[5]?.cableVDO, 0x0008_2042)
    }

    /// A cable whose Discover Identity ACK carries only the ID Header VDO
    /// (legal for some passive cables) must not have that VDO mislabeled as
    /// the Cable VDO — low 16 bits of <012c0018> LE-decoded (0x18002c01) are
    /// 0x2c01 = 11265, i.e. the node's own Vendor ID.
    func testOnlyIDHeaderVDOYieldsNilCableVDO() {
        let nodes = [
            node(desc: "Port-USB-C@6/CC/SOP'", vid: 11265, pid: 0,
                 vdos: [Data([0x01, 0x2c, 0x00, 0x18])], productType: "Passive Cable"),
        ]
        let byPort = USBIdentityParser.parse(nodes)
        XCTAssertNil(byPort[6]?.cableVDO)
    }

    /// A zero placeholder as the last VDO element must not shadow a valid,
    /// non-zero, non-ID-header Cable VDO earlier in the array — the
    /// backward scan keeps looking rather than stopping at the first zero.
    func testZeroLastVDOFallsBackToEarlierValidCableVDO() {
        let nodes = [
            node(desc: "Port-USB-C@7/CC/SOP'", vid: 11265, pid: 0,
                 vdos: [
                    Data([0x01, 0x2c, 0x00, 0x18]), // ID Header VDO (VID 11265)
                    Data([0x42, 0x20, 0x08, 0x00]),  // real Cable VDO (identity.txt)
                    Data([0x00, 0x00, 0x00, 0x00]),  // zero placeholder, last element
                 ], productType: "Passive Cable"),
        ]
        let byPort = USBIdentityParser.parse(nodes)
        XCTAssertEqual(byPort[7]?.cableVDO, 0x0008_2042)
    }
}
