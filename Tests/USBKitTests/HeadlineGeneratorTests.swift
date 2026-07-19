import XCTest
@testable import USBKit

/// Reading of the "slow/charge-only cable" branch: the plan's phrase covers a
/// port where nothing is really *using* the connection well — either no device
/// is attached at all (charge-only cable) or the cable itself can't do better
/// than USB 2.0 / unknown speed. Per the task brief's resolved ambiguity, this
/// implementation fires only when `hasDevice == false` AND the cable's speed is
/// `.usb2` or `.unknown`. A cable that *does* have a real device attached over a
/// USB 2.0 link (hasDevice == true) is treated as a normal, if slow, "USB device"
/// rather than relabeled "charge-only" — the device is genuinely there and in use.
final class HeadlineGeneratorTests: XCTestCase {
    private func cable(speed: DataSpeed, thunderbolt: Bool = false, display: Bool = false) -> CableCapability {
        CableCapability(
            maxPowerWatts: nil,
            pdProfiles: [],
            dataSpeed: speed,
            supportsThunderbolt: thunderbolt,
            supportsDisplayPort: display,
            hasEMarker: false,
            isOptical: false
        )
    }

    func testNothingConnected() {
        let headline = HeadlineGenerator.headline(
            connectionActive: false,
            cable: cable(speed: .usb4Gen4_80, thunderbolt: true, display: true),
            chargerMaxWatts: 100,
            hasDisplay: true,
            hasThunderbolt: true,
            hasDevice: true
        )
        XCTAssertEqual(headline, "Nothing connected")
    }

    func testThunderboltTakesPriority() {
        let headline = HeadlineGenerator.headline(
            connectionActive: true,
            cable: cable(speed: .thunderbolt40, thunderbolt: true),
            chargerMaxWatts: 100,
            hasDisplay: true,
            hasThunderbolt: true,
            hasDevice: true
        )
        XCTAssertEqual(headline, "Thunderbolt / USB4")
    }

    func testDisplayWhenNoThunderbolt() {
        let headline = HeadlineGenerator.headline(
            connectionActive: true,
            cable: cable(speed: .usb10Gbps, display: true),
            chargerMaxWatts: 100,
            hasDisplay: true,
            hasThunderbolt: false,
            hasDevice: false
        )
        XCTAssertEqual(headline, "USB-C with video")
    }

    func testChargerPresentWhenNoDisplayOrThunderbolt() {
        let headline = HeadlineGenerator.headline(
            connectionActive: true,
            cable: cable(speed: .usb5Gbps),
            chargerMaxWatts: 96,
            hasDisplay: false,
            hasThunderbolt: false,
            hasDevice: false
        )
        XCTAssertEqual(headline, "Charging \u{00B7} 96W charger")
    }

    func testSlowChargeOnlyCableUsb2NoDevice() {
        let headline = HeadlineGenerator.headline(
            connectionActive: true,
            cable: cable(speed: .usb2),
            chargerMaxWatts: nil,
            hasDisplay: false,
            hasThunderbolt: false,
            hasDevice: false
        )
        XCTAssertEqual(headline, "Slow USB device or charge-only cable")
    }

    func testSlowChargeOnlyCableUnknownSpeedNoDevice() {
        let headline = HeadlineGenerator.headline(
            connectionActive: true,
            cable: cable(speed: .unknown),
            chargerMaxWatts: nil,
            hasDisplay: false,
            hasThunderbolt: false,
            hasDevice: false
        )
        XCTAssertEqual(headline, "Slow USB device or charge-only cable")
    }

    func testUsb2CableWithRealDeviceIsUSBDeviceNotChargeOnly() {
        // hasDevice == true over a USB 2.0 cable: per the resolved reading, this is
        // a genuine (if slow) device, not the "charge-only cable" case.
        let headline = HeadlineGenerator.headline(
            connectionActive: true,
            cable: cable(speed: .usb2),
            chargerMaxWatts: nil,
            hasDisplay: false,
            hasThunderbolt: false,
            hasDevice: true
        )
        XCTAssertEqual(headline, "USB device")
    }

    func testFastCableWithDeviceIsUSBDevice() {
        let headline = HeadlineGenerator.headline(
            connectionActive: true,
            cable: cable(speed: .usb10Gbps),
            chargerMaxWatts: nil,
            hasDisplay: false,
            hasThunderbolt: false,
            hasDevice: true
        )
        XCTAssertEqual(headline, "USB device")
    }

    func testNoCableFallsThroughToUSBDevice() {
        let headline = HeadlineGenerator.headline(
            connectionActive: true,
            cable: nil,
            chargerMaxWatts: nil,
            hasDisplay: false,
            hasThunderbolt: false,
            hasDevice: false
        )
        XCTAssertEqual(headline, "USB device")
    }
}
