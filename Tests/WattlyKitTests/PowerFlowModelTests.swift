import XCTest
@testable import BatteryKit
@testable import WattlyKit

final class PowerFlowModelTests: XCTestCase {

    private func status(ac: Bool, charging: Bool, mA: Double, adapter: Double? = 68) -> BatteryStatus {
        BatteryStatus(
            currentPercent: 95, rawPercent: nil, maxCapacity: 5698, designCapacity: 6249,
            cycleCount: 151, temperature: 30, voltage: 12.9, amperage: mA,
            isCharging: charging, isACConnected: ac, timeToFull: nil, timeToEmpty: nil,
            adapterWatts: ac ? adapter : nil, manufactureDate: nil, adapterName: nil,
            adapterDescription: nil, adapterVoltage: nil, adapterAmperage: nil
        )
    }

    func testIdleOnAdapterDoesNotReportRatingAsDraw() {
        let flow = PowerFlowData.from(status(ac: true, charging: false, mA: 0))
        XCTAssertEqual(flow.direction, .idle)
        XCTAssertFalse(flow.systemWattsKnown, "68W is the adapter's rating, not the Mac's draw")
        XCTAssertEqual(flow.adapterRatedWatts, 68)
    }

    func testIdleOnAdapterUsesMeasuredDrawWhenAvailable() {
        let flow = PowerFlowData.from(status(ac: true, charging: false, mA: 0), measuredSystemWatts: 11.5)
        XCTAssertTrue(flow.systemWattsKnown)
        XCTAssertEqual(flow.systemWatts, 11.5, accuracy: 0.001)
    }

    func testOnBatteryDrawIsBatteryOutput() {
        let flow = PowerFlowData.from(status(ac: false, charging: false, mA: -1000))
        XCTAssertEqual(flow.direction, .discharging)
        XCTAssertTrue(flow.systemWattsKnown)
        XCTAssertEqual(flow.systemWatts, 12.9, accuracy: 0.01)
    }

    func testChargingWithoutMeasurementKeepsBatteryRateOnly() {
        let flow = PowerFlowData.from(status(ac: true, charging: true, mA: 2000))
        XCTAssertEqual(flow.direction, .charging)
        XCTAssertEqual(flow.batteryWatts, 25.8, accuracy: 0.01)
        XCTAssertFalse(flow.systemWattsKnown)
    }
}
