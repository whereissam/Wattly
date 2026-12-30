import XCTest
@testable import WattlyKit

final class SystemChargeLimitTests: XCTestCase {
    func testTargetRoundsDownToAStep() {
        XCTAssertEqual(SystemChargeLimit.target(forLimit: 80, controlEnabled: true), 80)
        XCTAssertEqual(SystemChargeLimit.target(forLimit: 84, controlEnabled: true), 80)
        XCTAssertEqual(SystemChargeLimit.target(forLimit: 85, controlEnabled: true), 85)
        XCTAssertEqual(SystemChargeLimit.target(forLimit: 99, controlEnabled: true), 95)
    }

    func testTargetOffBelowMinimumAt100OrWhenDisabled() {
        XCTAssertNil(SystemChargeLimit.target(forLimit: 79, controlEnabled: true))
        XCTAssertNil(SystemChargeLimit.target(forLimit: 50, controlEnabled: true))
        XCTAssertNil(SystemChargeLimit.target(forLimit: 100, controlEnabled: true))
        XCTAssertNil(SystemChargeLimit.target(forLimit: 80, controlEnabled: false))
    }

    /// Reading must never crash, whatever the OS offers.
    func testReadsAreSafe() {
        let s = SystemChargeLimit.shared
        _ = s.isSupported
        _ = s.currentLimit
        _ = s.optimizedChargingState
    }
}
