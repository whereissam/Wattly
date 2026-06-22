import Foundation
import BatteryKit

/// Computed power flow data derived from battery status.
public struct PowerFlowData: Sendable {
    /// Direction of power flow through the system.
    public enum FlowDirection: String, Sendable {
        case charging
        case discharging
        case idle
        /// AC connected but underpowered — battery supplements the charger.
        case supplementing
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
            // AC + charging: adapter supplies system + charges battery.
            // Battery amperage only reflects charge current, not system load.
            // Use adapter wattage from IOKit to compute system consumption.
            let adapterTotal = status.adapterWatts ?? batteryPower
            let systemPower = max(0, adapterTotal - batteryPower)
            return PowerFlowData(
                adapterWatts: adapterTotal,
                systemWatts: systemPower,
                batteryWatts: batteryPower,
                direction: .charging
            )
        }

        // AC connected but battery discharging → underpowered charger.
        if status.amperage < 0 && batteryPower > 0.1 {
            let adapterPower = status.adapterWatts ?? 0
            return PowerFlowData(
                adapterWatts: adapterPower,
                systemWatts: adapterPower + batteryPower,
                batteryWatts: batteryPower,
                direction: .supplementing
            )
        }

        // AC + not charging (full or inhibited): adapter powers only the system.
        // Battery amperage is ~0 so we use adapter wattage if available.
        let systemPower = status.adapterWatts ?? 0
        return PowerFlowData(
            adapterWatts: systemPower,
            systemWatts: systemPower,
            batteryWatts: 0,
            direction: .idle
        )
    }
}
