import XCTest
@testable import USBKit

final class USBRegistryParserTests: XCTestCase {
    private func hpmNode() -> [String: Any] {
        [
            "Description": "Port-USB-C@1",
            "ActiveCable": true,
            "OpticalCable": false,
            "IOAccessoryUSBSuperSpeedActive": true,
            "ConnectionActive": true,
            "PlugOrientation": 0,
            "TransportsSupported": ["CC", "USB2", "USB3", "CIO", "DisplayPort"],
        ]
    }

    func testParseHPMExtractsPortAndFlags() {
        let port = USBRegistryParser.parseHPM(hpmNode())
        XCTAssertEqual(port?.portNumber, 1)
        XCTAssertEqual(port?.name, "Port-USB-C@1")
        XCTAssertEqual(port?.hasEMarker, true)
        XCTAssertEqual(port?.isOptical, false)
        XCTAssertEqual(port?.superSpeedActive, true)
        XCTAssertEqual(port?.connectionActive, true)
        XCTAssertEqual(port?.transports, ["CC", "USB2", "USB3", "CIO", "DisplayPort"])
    }

    func testParseHPMReturnsNilWithoutPortNumber() {
        XCTAssertNil(USBRegistryParser.parseHPM(["Description": "not-a-port"]))
    }

    func testParsePowerSourcesGroupsByPortAndTakesMaxWatts() {
        let nodes: [[String: Any]] = [
            [
                "ParentBuiltInPortNumber": 3,
                "PowerSourceOptions": [
                    ["Max Current (mA)": 3000, "Max Power (mW)": 15000, "Voltage (mV)": 5000],
                    ["Max Current (mA)": 5000, "Max Power (mW)": 100000, "Voltage (mV)": 20000],
                ],
            ],
            [
                "ParentBuiltInPortNumber": 3,
                "PowerSourceOptions": [
                    ["Max Current (mA)": 500, "Max Power (mW)": 2500, "Voltage (mV)": 5000],
                ],
            ],
        ]
        let byPort = USBRegistryParser.parsePowerSources(nodes)
        XCTAssertEqual(byPort[3]?.maxPowerWatts, 100)          // 100000 mW → 100 W
        XCTAssertEqual(byPort[3]?.profiles.count, 3)           // merged across both nodes
    }
}
