import XCTest
@testable import USBKit

final class CableVDODecoderTests: XCTestCase {
    private struct Oracle: Decodable { let rows: [Row] }
    private struct Row: Decodable {
        let vdo: String; let speed: String; let currentAmps: Int
        let maxVolts: Int; let watts: Int; let type: String
    }
    private func speed(_ s: String) -> DataSpeed {
        switch s {
        case "usb2": return .usb2
        case "usb5Gbps": return .usb5Gbps
        case "usb10Gbps": return .usb10Gbps
        case "usb4Gen3_40": return .usb4Gen3_40
        case "usb4Gen4_80": return .usb4Gen4_80
        default: return .unknown
        }
    }
    func testDecodesEveryOracleRow() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "cable-vdo-oracle", withExtension: "json"))
        let oracle = try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: url))
        XCTAssertGreaterThan(oracle.rows.count, 20)
        for row in oracle.rows {
            let raw = UInt32(row.vdo.dropFirst(2), radix: 16)!   // strip "0x"
            let d = CableVDODecoder.decode(raw)
            XCTAssertEqual(d.dataSpeed, speed(row.speed), "speed for \(row.vdo)")
            XCTAssertEqual(d.currentAmps, row.currentAmps, "current for \(row.vdo)")
            XCTAssertEqual(d.maxVolts, row.maxVolts, "volts for \(row.vdo)")
            XCTAssertEqual(d.watts, row.watts, "watts for \(row.vdo)")
            XCTAssertEqual(d.isActive, row.type == "active", "type for \(row.vdo)")
        }
    }
}
