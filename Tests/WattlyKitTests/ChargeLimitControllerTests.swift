import XCTest
@testable import BatteryKit
@testable import WattlyKit

final class ChargeLimitControllerTests: XCTestCase {

    private func status(percent: Int) -> BatteryStatus {
        BatteryStatus(
            currentPercent: percent, rawPercent: nil, maxCapacity: 5698, designCapacity: 6249,
            cycleCount: 151, temperature: 30, voltage: 12.9, amperage: 0,
            isCharging: false, isACConnected: true, timeToFull: nil, timeToEmpty: nil,
            adapterWatts: 68, manufactureDate: nil, adapterName: nil,
            adapterDescription: nil, adapterVoltage: nil, adapterAmperage: nil
        )
    }

    /// Regression: with no helper installed the dashboard said
    /// "Discharging to 80%" / "Limit Reached" although nothing was enforced.
    func testNoHelperNeverReportsEnforcement() async throws {
        let keys = SMCKeySet(chargeLimitKey: nil, inhibitChargingKey: "CHTE", inhibitChargingFallbackKey: nil,
                             forceDischargeKey: "CH0I", magSafeLEDKey: nil)
        let hw = HardwareInfo(modelIdentifier: "Mac16,8", chipFamily: .m4, support: .partial, smcKeys: keys)
        let controller = ChargeLimitController(helperClient: HelperClient(), hardwareInfo: hw)
        controller.limitPercent = 80
        controller.dischargeEnabled = true

        let states = StateLog()
        controller.onStateChange = { states.append($0) }
        controller.start()
        controller.evaluate(status: status(percent: 95))
        try await Task.sleep(nanoseconds: 300_000_000)
        controller.stop()

        XCTAssertFalse(states.all.isEmpty)
        XCTAssertFalse(states.all.contains { $0.isDischarging }, "claimed discharging without a helper")
        XCTAssertFalse(states.all.contains { $0.isInhibiting }, "claimed charging paused without a helper")
    }

    /// Regression: calls to an unreachable helper must fail, not wait forever.
    func testHelperCallFailsWhenNotConnected() async {
        do {
            try await HelperClient().setForceDischarge(enabled: true)
            XCTFail("expected an error")
        } catch {}
    }
}

private final class StateLog: @unchecked Sendable {
    private let lock = NSLock()
    private var states: [ChargeControlState] = []
    func append(_ s: ChargeControlState) { lock.withLock { states.append(s) } }
    var all: [ChargeControlState] { lock.withLock { states } }
}
