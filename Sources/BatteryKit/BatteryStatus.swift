import Foundation

/// Snapshot of current battery state.
public struct BatteryStatus: Codable, Sendable {
    /// Current charge percentage (0-100), macOS-smoothed value
    public let currentPercent: Int
    /// Raw hardware battery percentage from AppleRawCurrentCapacity / AppleRawMaxCapacity.
    /// May differ from `currentPercent` because macOS smooths the reported value.
    public let rawPercent: Int?
    /// Current maximum capacity in mAh
    public let maxCapacity: Int
    /// Original design capacity in mAh
    public let designCapacity: Int
    /// Battery cycle count
    public let cycleCount: Int
    /// Battery temperature in Celsius
    public let temperature: Double
    /// Current voltage in Volts
    public let voltage: Double
    /// Current draw in mA (negative = discharging)
    public let amperage: Double
    /// Whether the battery is currently charging
    public let isCharging: Bool
    /// Whether AC power is connected
    public let isACConnected: Bool
    /// Time to full charge in minutes (nil if not charging)
    public let timeToFull: Int?
    /// Time to empty in minutes (nil if charging)
    public let timeToEmpty: Int?
    /// Adapter wattage from IOKit AdapterDetails (nil if not on AC or unavailable)
    public let adapterWatts: Double?
    /// Battery manufacture date decoded from IORegistry ManufactureDate bitfield
    public let manufactureDate: Date?
    /// Adapter name from IOKit AdapterDetails (e.g. "96W USB-C Power Adapter")
    public let adapterName: String?
    /// Adapter description from IOKit AdapterDetails
    public let adapterDescription: String?
    /// Adapter voltage in volts from IOKit AdapterDetails
    public let adapterVoltage: Double?
    /// Adapter amperage in amps from IOKit AdapterDetails
    public let adapterAmperage: Double?

    /// Battery health as percentage (maxCapacity / designCapacity * 100)
    public var healthPercent: Double {
        guard designCapacity > 0 else { return 0 }
        return Double(maxCapacity) / Double(designCapacity) * 100.0
    }

    /// Power source description
    public var powerSourceDescription: String {
        isACConnected ? "AC Power" : "Battery"
    }
}
