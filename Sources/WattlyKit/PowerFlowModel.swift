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

    /// Power delivered by the AC adapter in watts (0 when unknown or on battery).
    public let adapterWatts: Double
    /// System power consumption in watts. Only meaningful when `systemWattsKnown`.
    public let systemWatts: Double
    /// Battery charge/discharge rate in watts (always measured: voltage × current).
    public let batteryWatts: Double
    /// Current flow direction
    public let direction: FlowDirection
    /// False when the Mac's draw could not be measured (on AC with no SMC power
    /// reading). The adapter's *rating* is not its delivery, so we don't guess.
    public let systemWattsKnown: Bool
    /// The adapter's rated wattage (e.g. 70W USB-C adapter → 68), if connected.
    public let adapterRatedWatts: Double?

    public init(
        adapterWatts: Double,
        systemWatts: Double,
        batteryWatts: Double,
        direction: FlowDirection,
        systemWattsKnown: Bool = true,
        adapterRatedWatts: Double? = nil
    ) {
        self.adapterWatts = adapterWatts
        self.systemWatts = systemWatts
        self.batteryWatts = batteryWatts
        self.direction = direction
        self.systemWattsKnown = systemWattsKnown
        self.adapterRatedWatts = adapterRatedWatts
    }

    /// Compute power flow from a battery status snapshot.
    ///
    /// - Parameter measuredSystemWatts: live system power from the SMC (`PSTR`),
    ///   when available. Without it, system draw on AC is reported as unknown.
    /// - Parameter forcedDischarge: Wattly is draining the battery while the
    ///   charger is plugged in. macOS then reports no adapter; we keep its
    ///   rating so the UI shows it as plugged in but not supplying power.
    public static func from(_ status: BatteryStatus, measuredSystemWatts: Double? = nil,
                            forcedDischarge: Bool = false) -> PowerFlowData {
        let batteryPower = status.voltage * abs(status.amperage) / 1000.0
        let measured = measuredSystemWatts.flatMap { $0 > 0 ? $0 : nil }
        let rated = (status.isACConnected || forcedDischarge) ? status.adapterWatts : nil

        if !status.isACConnected {
            // On battery (or forced discharge): the battery's output *is* the system's draw.
            return PowerFlowData(
                adapterWatts: 0,
                systemWatts: measured ?? batteryPower,
                batteryWatts: batteryPower,
                direction: batteryPower > 0.1 || forcedDischarge ? .discharging : .idle,
                systemWattsKnown: measured != nil || batteryPower > 0.1,
                adapterRatedWatts: forcedDischarge ? rated : nil
            )
        }

        if status.isCharging && status.amperage > 0 {
            // AC + charging: adapter supplies the system and charges the battery.
            if let measured {
                return PowerFlowData(
                    adapterWatts: measured + batteryPower,
                    systemWatts: measured,
                    batteryWatts: batteryPower,
                    direction: .charging,
                    adapterRatedWatts: rated
                )
            }
            return PowerFlowData(
                adapterWatts: 0,
                systemWatts: 0,
                batteryWatts: batteryPower,
                direction: .charging,
                systemWattsKnown: false,
                adapterRatedWatts: rated
            )
        }

        // AC connected but battery discharging → underpowered charger.
        if status.amperage < 0 && batteryPower > 0.1 {
            let system = measured ?? 0
            return PowerFlowData(
                adapterWatts: measured.map { max(0, $0 - batteryPower) } ?? 0,
                systemWatts: system,
                batteryWatts: batteryPower,
                direction: .supplementing,
                systemWattsKnown: measured != nil,
                adapterRatedWatts: rated
            )
        }

        // AC + not charging (full or held at a limit): adapter powers only the system.
        return PowerFlowData(
            adapterWatts: measured ?? 0,
            systemWatts: measured ?? 0,
            batteryWatts: 0,
            direction: .idle,
            systemWattsKnown: measured != nil,
            adapterRatedWatts: rated
        )
    }
}
