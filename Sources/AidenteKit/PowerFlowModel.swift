import Foundation
import BatteryKit

/// Computed power flow data derived from battery status.
public struct PowerFlowData: Sendable {
    /// Direction of power flow through the system.
    public enum FlowDirection: String, Sendable {
        case charging
        case discharging
        case idle
    }

    /// Power from AC adapter in watts (estimated from battery charge rate)
    public let adapterWatts: Double
    /// Estimated system power consumption in watts
    public let systemWatts: Double
    /// Battery charge/discharge rate in watts
    public let batteryWatts: Double
    /// Current flow direction
    public let direction: FlowDirection

    /// Compute power flow from a battery status snapshot.
    public static func from(_ status: BatteryStatus) -> PowerFlowData {
        let batteryPower = status.voltage * abs(status.amperage) / 1000.0

        if !status.isACConnected {
            // On battery: battery powers the system
            return PowerFlowData(
                adapterWatts: 0,
                systemWatts: batteryPower,
                batteryWatts: batteryPower,
                direction: batteryPower > 0.1 ? .discharging : .idle
            )
        }

        if status.isCharging && status.amperage > 0 {
            // AC + charging: adapter supplies system + charges battery
            return PowerFlowData(
                adapterWatts: batteryPower,
                systemWatts: 0,
                batteryWatts: batteryPower,
                direction: .charging
            )
        }

        // AC + not charging (full or inhibited)
        return PowerFlowData(
            adapterWatts: 0,
            systemWatts: 0,
            batteryWatts: 0,
            direction: .idle
        )
    }
}
