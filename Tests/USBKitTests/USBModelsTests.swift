import XCTest
@testable import USBKit

final class USBModelsTests: XCTestCase {
    func testPowerProfileWattsRoundsToWholeWatts() {
        // 20 V * 5 A = 100 W. Stored as mV * mA / 1_000_000.
        let profile = PowerProfile(voltageMillivolts: 20_000, currentMilliamps: 5_000)
        XCTAssertEqual(profile.watts, 100)
    }

    func testDataSpeedDisplayNames() {
        XCTAssertEqual(DataSpeed.usb2.displayName, "USB 2.0 (480 Mbps)")
        XCTAssertEqual(DataSpeed.usb5Gbps.displayName, "5 Gbps")
        XCTAssertEqual(DataSpeed.usb10Gbps.displayName, "10 Gbps")
        XCTAssertEqual(DataSpeed.thunderbolt40.displayName, "Thunderbolt / USB4 (40 Gbps)")
        XCTAssertEqual(DataSpeed.thunderbolt120.displayName, "Thunderbolt 5 (up to 120 Gbps)")
        XCTAssertEqual(DataSpeed.unknown.displayName, "Unknown")
    }

    func testPortStatusIdentifiableUsesPortNumber() {
        let status = USBPortStatus(portNumber: 3, name: "Port-USB-C@3",
                                   plugOrientation: 0, connectionActive: false,
                                   cable: nil, device: nil)
        XCTAssertEqual(status.id, 3)
    }
}
