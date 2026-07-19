import XCTest
@testable import USBKit

final class CapabilitySummarizerTests: XCTestCase {
    func testFullThunderboltCable() {
        let cable = CableCapability(
            maxPowerWatts: 100,
            pdProfiles: [],
            dataSpeed: .usb10Gbps,
            supportsThunderbolt: true,
            supportsDisplayPort: true,
            hasEMarker: true,
            isOptical: false
        )
        XCTAssertEqual(CapabilitySummarizer.summarize(cable), [
            "This cable can charge at up to 100 W and move data at 10 Gbps.",
            "It supports Thunderbolt and video output over USB-C.",
        ])
    }

    func testChargeOnlyCable() {
        let cable = CableCapability(
            maxPowerWatts: 60,
            pdProfiles: [],
            dataSpeed: .usb2,
            supportsThunderbolt: false,
            supportsDisplayPort: false,
            hasEMarker: true,
            isOptical: false
        )
        XCTAssertEqual(CapabilitySummarizer.summarize(cable), [
            "This cable can charge at up to 60 W and move data at USB 2.0 (480 Mbps).",
        ])
    }

    func testNoEMarkerUnknownSpeed() {
        let cable = CableCapability(
            maxPowerWatts: 15,
            pdProfiles: [],
            dataSpeed: .unknown,
            supportsThunderbolt: false,
            supportsDisplayPort: false,
            hasEMarker: false,
            isOptical: false
        )
        XCTAssertEqual(CapabilitySummarizer.summarize(cable), [
            "This cable can charge at up to 15 W.",
            "It has no identification chip, so its data speed can't be read — it's likely a basic charge-only cable.",
        ])
    }

    func testNoCable() {
        XCTAssertEqual(CapabilitySummarizer.summarize(nil), [])
    }

    // MARK: - Deferred from Task 2 review

    func testDataOnlyLineWhenPowerUnknown() {
        let cable = CableCapability(
            maxPowerWatts: nil,
            pdProfiles: [],
            dataSpeed: .usb5Gbps,
            supportsThunderbolt: false,
            supportsDisplayPort: false,
            hasEMarker: true,
            isOptical: false
        )
        XCTAssertEqual(CapabilitySummarizer.summarize(cable), [
            "This cable moves data at 5 Gbps.",
        ])
    }

    func testOpticalCableFeatureLine() {
        let cable = CableCapability(
            maxPowerWatts: 100,
            pdProfiles: [],
            dataSpeed: .thunderbolt40,
            supportsThunderbolt: false,
            supportsDisplayPort: false,
            hasEMarker: true,
            isOptical: true
        )
        XCTAssertEqual(CapabilitySummarizer.summarize(cable), [
            "This cable can charge at up to 100 W and move data at Thunderbolt / USB4 (40 Gbps).",
            "It supports an optical link.",
        ])
    }

    func testEMarkerAllUnknownReturnsNoLines() {
        // Pending concern from Task 2 review: an e-marker chip is present but nothing
        // could be decoded from it (no vendor, no ratings) and no speed/power is known
        // either. There is nothing meaningful to tell the user, so the summarizer
        // intentionally emits no lines here — this documents/locks in that behavior.
        let cable = CableCapability(
            maxPowerWatts: nil,
            pdProfiles: [],
            dataSpeed: .unknown,
            supportsThunderbolt: false,
            supportsDisplayPort: false,
            hasEMarker: true,
            isOptical: false,
            eMarker: CableEMarker(
                vendorID: 0,
                productID: 0,
                vendorName: nil,
                productType: nil,
                rawVDO: nil,
                ratedCurrentAmps: nil,
                ratedMaxVolts: nil,
                ratedWatts: nil,
                isActive: false
            )
        )
        XCTAssertEqual(CapabilitySummarizer.summarize(cable), [])
    }

    // MARK: - Task 12: manufacturer + ratings lines

    func testManufacturerLine() {
        let cable = CableCapability(
            maxPowerWatts: 100,
            pdProfiles: [],
            dataSpeed: .usb10Gbps,
            supportsThunderbolt: false,
            supportsDisplayPort: false,
            hasEMarker: true,
            isOptical: false,
            eMarker: CableEMarker(
                vendorID: 0x05AC,
                productID: 0,
                vendorName: "Apple",
                productType: "Active Cable",
                rawVDO: nil,
                ratedCurrentAmps: nil,
                ratedMaxVolts: nil,
                ratedWatts: nil,
                isActive: true
            )
        )
        XCTAssertEqual(CapabilitySummarizer.summarize(cable), [
            "This cable can charge at up to 100 W and move data at 10 Gbps.",
            "Made by Apple",
        ])
    }

    func testEMarkerRatingsLine() {
        let cable = CableCapability(
            maxPowerWatts: 100,
            pdProfiles: [],
            dataSpeed: .usb10Gbps,
            supportsThunderbolt: false,
            supportsDisplayPort: false,
            hasEMarker: true,
            isOptical: false,
            eMarker: CableEMarker(
                vendorID: 0x05AC,
                productID: 0,
                vendorName: "Apple",
                productType: "Active Cable",
                rawVDO: nil,
                ratedCurrentAmps: 5,
                ratedMaxVolts: 20,
                ratedWatts: 100,
                isActive: true
            )
        )
        XCTAssertEqual(CapabilitySummarizer.summarize(cable), [
            "This cable can charge at up to 100 W and move data at 10 Gbps.",
            "Made by Apple",
            "Cable rated for 5 A at up to 20 V (~100 W)",
        ])
    }

    func testPartialRatingsOmitRatingsLine() {
        // Only one of the three rated fields is known (plausible with real VDO
        // decoding, e.g. amperage decodable but voltage/wattage not). The
        // ratings line requires all three, so it should be silently omitted
        // while the manufacturer line — which only depends on vendorName —
        // still renders. Locks in that the all-or-nothing guard is intentional.
        let cable = CableCapability(
            maxPowerWatts: 100,
            pdProfiles: [],
            dataSpeed: .usb10Gbps,
            supportsThunderbolt: false,
            supportsDisplayPort: false,
            hasEMarker: true,
            isOptical: false,
            eMarker: CableEMarker(
                vendorID: 0x05AC,
                productID: 0,
                vendorName: "Apple",
                productType: "Active Cable",
                rawVDO: nil,
                ratedCurrentAmps: 5,
                ratedMaxVolts: nil,
                ratedWatts: nil,
                isActive: true
            )
        )
        XCTAssertEqual(CapabilitySummarizer.summarize(cable), [
            "This cable can charge at up to 100 W and move data at 10 Gbps.",
            "Made by Apple",
        ])
    }
}
