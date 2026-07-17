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

    func testExtendedDataSpeedDisplayNames() {
        XCTAssertEqual(DataSpeed.usb4Gen3_40.displayName, "USB4 Gen 3 (40 Gbps)")
        XCTAssertEqual(DataSpeed.usb4Gen4_80.displayName, "USB4 Gen 4 (80 Gbps)")
        XCTAssertEqual(DataSpeed.thunderbolt120.displayName, "Thunderbolt 5 (up to 120 Gbps)")
    }

    func testDiagnosticAndTrustSignalConstruct() {
        let d = Diagnostic(kind: .charging, severity: .good, title: "Charging well at 96W", detail: "")
        XCTAssertEqual(d.severity, .good)
        let t = TrustSignal(severity: .warning, title: "Unregistered vendor", detail: "VID 0x0138 is not in the USB-IF list.")
        XCTAssertEqual(t.severity, .warning)
    }

    func testConnectedDeviceTreeNests() {
        let child = ConnectedDevice(name: "USB2.0 Hub", manufacturer: nil, vendorID: nil, negotiatedSpeed: "high_speed", children: [])
        let parent = ConnectedDevice(name: "USB2.1 Hub", manufacturer: "GenesysLogic", vendorID: 0x05E3, negotiatedSpeed: "high_speed", children: [child])
        XCTAssertEqual(parent.children.first?.name, "USB2.0 Hub")
    }
}
