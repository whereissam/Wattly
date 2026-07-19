import XCTest
@testable import USBKit

final class TrustSignalEngineTests: XCTestCase {

    private func marker(
        vendorID: Int = 0x1234,
        productID: Int = 1,
        vendorName: String? = "Acme Cables Inc.",
        ratedWatts: Int? = 100,
        ratedMaxVolts: Int? = 20
    ) -> CableEMarker {
        CableEMarker(
            vendorID: vendorID, productID: productID, vendorName: vendorName,
            productType: "Active Cable", rawVDO: nil, ratedCurrentAmps: 5,
            ratedMaxVolts: ratedMaxVolts, ratedWatts: ratedWatts, isActive: true
        )
    }

    // Rule: no e-marker at all → basic cable is normal, not flagged.
    func testNoEMarkerProducesNoSignals() {
        XCTAssertTrue(TrustSignalEngine.signals(for: nil).isEmpty)
    }

    // Rule 1: e-marker present but vendorName == nil (unregistered VID) → info.
    func testUnregisteredVendorProducesInfoSignal() {
        let eMarker = marker(vendorID: 0x0138, vendorName: nil)
        let signals = TrustSignalEngine.signals(for: eMarker)
        XCTAssertEqual(signals.count, 1)
        guard case .info = signals[0].severity else {
            return XCTFail("expected .info severity, got \(signals[0].severity)")
        }
        XCTAssertEqual(signals[0].title, "Vendor not in the USB-IF list")
    }

    // Rule 2: vendorID == 0 && productID == 0 → warning "Blank e-marker identity".
    func testBlankIdentityProducesWarningSignal() {
        let eMarker = marker(vendorID: 0, productID: 0, vendorName: nil)
        let signals = TrustSignalEngine.signals(for: eMarker)
        XCTAssertEqual(signals.count, 1)
        guard case .warning = signals[0].severity else {
            return XCTFail("expected .warning severity, got \(signals[0].severity)")
        }
        XCTAssertEqual(signals[0].title, "Blank e-marker identity")
    }

    // Rule 3a: ratedWatts > 240 → warning "Power rating outside USB-PD range".
    func testExcessiveWattsProducesWarningSignal() {
        let eMarker = marker(ratedWatts: 250, ratedMaxVolts: 20)
        let signals = TrustSignalEngine.signals(for: eMarker)
        XCTAssertEqual(signals.count, 1)
        guard case .warning = signals[0].severity else {
            return XCTFail("expected .warning severity, got \(signals[0].severity)")
        }
        XCTAssertEqual(signals[0].title, "Power rating outside USB-PD range")
    }

    // Rule 3b: ratedMaxVolts > 50 → warning "Power rating outside USB-PD range".
    func testExcessiveVoltsProducesWarningSignal() {
        let eMarker = marker(ratedWatts: 100, ratedMaxVolts: 60)
        let signals = TrustSignalEngine.signals(for: eMarker)
        XCTAssertEqual(signals.count, 1)
        guard case .warning = signals[0].severity else {
            return XCTFail("expected .warning severity, got \(signals[0].severity)")
        }
        XCTAssertEqual(signals[0].title, "Power rating outside USB-PD range")
    }

    // A normal, fully-registered, in-range e-marker → no signals.
    func testNormalEMarkerProducesNoSignals() {
        XCTAssertTrue(TrustSignalEngine.signals(for: marker()).isEmpty)
    }

    // Stacking decision: a blank identity (VID 0 / PID 0) also has vendorName == nil,
    // which would technically also match rule 1. We only emit rule 2's warning for
    // that case — rule 1's "unregistered vendor" signal would be redundant noise on
    // top of "blank e-marker identity" since they describe the same underlying fact
    // (no real vendor ID present).
    func testBlankIdentityDoesNotAlsoEmitUnregisteredVendorSignal() {
        let eMarker = marker(vendorID: 0, productID: 0, vendorName: nil)
        let signals = TrustSignalEngine.signals(for: eMarker)
        XCTAssertFalse(signals.contains { $0.title == "Vendor not in the USB-IF list" })
    }

    // Rules can stack when they describe distinct facts: unregistered vendor +
    // out-of-range power rating are independent observations, so both fire.
    func testUnregisteredVendorAndExcessiveWattsBothFire() {
        let eMarker = marker(vendorID: 0x0138, vendorName: nil, ratedWatts: 300)
        let signals = TrustSignalEngine.signals(for: eMarker)
        XCTAssertEqual(signals.count, 2)
        XCTAssertTrue(signals.contains { $0.title == "Vendor not in the USB-IF list" })
        XCTAssertTrue(signals.contains { $0.title == "Power rating outside USB-PD range" })
    }

    // Blank identity and out-of-range power rating are also independent facts
    // (unlike blank-identity vs. unregistered-vendor, which describe the same
    // fact), so both fire together.
    func testBlankIdentityAndExcessiveWattsBothFire() {
        let eMarker = marker(vendorID: 0, productID: 0, vendorName: nil, ratedWatts: 250)
        let signals = TrustSignalEngine.signals(for: eMarker)
        XCTAssertEqual(signals.count, 2)
        XCTAssertTrue(signals.contains { $0.title == "Blank e-marker identity" })
        XCTAssertTrue(signals.contains { $0.title == "Power rating outside USB-PD range" })
    }
}
