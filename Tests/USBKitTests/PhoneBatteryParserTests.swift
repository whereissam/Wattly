import XCTest
@testable import USBKit

final class PhoneBatteryParserTests: XCTestCase {
    /// Real iPhone 16 report (serials removed) while charging from a Mac's USB-C port.
    private func fixture() throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle.module.url(forResource: "iphone-smartbattery", withExtension: "plist")))
    }

    func testParsesRealReport() throws {
        let b = try XCTUnwrap(PhoneBatteryParser.parse(try fixture(), name: "Phone", productType: "iPhone17,3"))
        XCTAssertEqual(b.percent, 56)
        XCTAssertTrue(b.isCharging)
        XCTAssertTrue(b.externalConnected)
        XCTAssertEqual(b.voltageMillivolts, 4125)
        XCTAssertEqual(b.amperageMilliamps, 2339)
        XCTAssertEqual(b.batteryWatts, 9.648, accuracy: 0.001)
        XCTAssertEqual(b.powerInMilliwatts, 13107)
        XCTAssertEqual(b.systemLoadMilliwatts, 4265)
        XCTAssertEqual(b.cycleCount, 512)
        XCTAssertEqual(b.designCapacityMah, 3521)
        XCTAssertEqual(b.fullCapacityMah, 3185)
        XCTAssertEqual(b.healthPercent!, 90.46, accuracy: 0.01)
        XCTAssertNil(b.temperatureC)
        XCTAssertEqual(b.adapter?.watts, 15)
        XCTAssertEqual(b.adapter?.millivolts, 5000)
        XCTAssertEqual(b.adapter?.maxMilliamps, 3000)
        XCTAssertEqual(b.adapter?.description, "pd charger")
        XCTAssertEqual(b.adapter?.offers, [PowerProfile(voltageMillivolts: 5000, currentMilliamps: 3000)])
        XCTAssertEqual(b.slowChargingReason, 0)
    }

    func testGarbageIsNil() {
        XCTAssertNil(PhoneBatteryParser.parse(Data("ERROR: no device".utf8), name: "x", productType: nil))
    }
}
