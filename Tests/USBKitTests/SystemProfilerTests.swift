import XCTest
@testable import USBKit

final class SystemProfilerTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }

    func testThunderboltReceptacleSpeeds() throws {
        let speeds = ThunderboltTopologyParser.speedByReceptacle(try fixture("thunderbolt"))
        XCTAssertEqual(speeds[1], "Up to 120 Gb/s")
    }

    func testUSBDeviceTreeNestsHubsAndLAN() throws {
        let devices = USBDeviceTreeParser.devices(try fixture("usb"))
        let hub = devices.flatMap { [$0] + $0.children }.first { $0.name.contains("USB3.2 Hub") }
        XCTAssertNotNil(hub)
        XCTAssertEqual(hub?.manufacturer, "GenesysLogic")
        XCTAssertTrue(hub!.children.contains { $0.name.contains("LAN") })
    }

    func testMalformedYieldsEmpty() {
        XCTAssertTrue(ThunderboltTopologyParser.speedByReceptacle(Data("x".utf8)).isEmpty)
        XCTAssertTrue(USBDeviceTreeParser.devices(Data("x".utf8)).isEmpty)
    }
}
