import Foundation
import IOKit
import IOKit.ps

/// Reads battery information from IOKit (IOPowerSources + IORegistry).
public final class BatteryReader: Sendable {

    public init() {}

    /// Read current battery status. Combines IOPowerSources high-level API
    /// with IORegistry low-level access for richer data.
    public func readStatus() throws -> BatteryStatus {
        let registryData = readFromIORegistry()
        let powerSourceData = readFromPowerSources()

        // Prefer IORegistry for raw values, fall back to power sources
        let currentPercent = registryData.currentPercent
            ?? powerSourceData.currentPercent
            ?? 0
        let maxCapacity = registryData.maxCapacity
            ?? powerSourceData.maxCapacity
            ?? 0
        let designCapacity = registryData.designCapacity
            ?? powerSourceData.designCapacity
            ?? 0
        let cycleCount = registryData.cycleCount
            ?? powerSourceData.cycleCount
            ?? 0
        let isCharging = registryData.isCharging
            ?? powerSourceData.isCharging
            ?? false
        let isACConnected = registryData.isACConnected
            ?? powerSourceData.isACConnected
            ?? false

        // Temperature: IORegistry returns centidegrees, convert to Celsius
        let temperature: Double
        if let centidegrees = registryData.temperatureCentidegrees {
            temperature = Double(centidegrees) / 100.0
        } else {
            temperature = 0
        }

        // Voltage: IORegistry returns mV, convert to V
        let voltage: Double
        if let millivolts = registryData.voltageMV {
            voltage = Double(millivolts) / 1000.0
        } else {
            voltage = 0
        }

        // Amperage: IORegistry returns mA (signed)
        let amperage = Double(registryData.amperageMA ?? 0)

        let timeToFull = powerSourceData.timeToFull
        let timeToEmpty = powerSourceData.timeToEmpty

        let rawPercent = registryData.rawPercent
        let adapterWatts = registryData.adapterWatts

        return BatteryStatus(
            currentPercent: currentPercent,
            rawPercent: rawPercent,
            maxCapacity: maxCapacity,
            designCapacity: designCapacity,
            cycleCount: cycleCount,
            temperature: temperature,
            voltage: voltage,
            amperage: amperage,
            isCharging: isCharging,
            isACConnected: isACConnected,
            timeToFull: timeToFull,
            timeToEmpty: timeToEmpty,
            adapterWatts: adapterWatts,
            manufactureDate: registryData.manufactureDate,
            adapterName: registryData.adapterName,
            adapterDescription: registryData.adapterDescription,
            adapterVoltage: registryData.adapterVoltage,
            adapterAmperage: registryData.adapterAmperage
        )
    }
}

// MARK: - IOPowerSources (high-level API)

extension BatteryReader {

    struct PowerSourceData {
        var currentPercent: Int?
        var maxCapacity: Int?
        var designCapacity: Int?
        var cycleCount: Int?
        var isCharging: Bool?
        var isACConnected: Bool?
        var timeToFull: Int?
        var timeToEmpty: Int?
    }

    func readFromPowerSources() -> PowerSourceData {
        var data = PowerSourceData()

        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [Any],
              let firstSource = sources.first else {
            return data
        }

        guard let desc = IOPSGetPowerSourceDescription(blob, firstSource as CFTypeRef)?
            .takeUnretainedValue() as? [String: Any] else {
            return data
        }

        data.currentPercent = desc[kIOPSCurrentCapacityKey] as? Int
        data.maxCapacity = desc[kIOPSMaxCapacityKey] as? Int
        data.designCapacity = desc[kIOPSDesignCapacityKey] as? Int
        data.isCharging = desc[kIOPSIsChargingKey] as? Bool
        data.cycleCount = desc["Cycle Count"] as? Int

        if let state = desc[kIOPSPowerSourceStateKey] as? String {
            data.isACConnected = (state == kIOPSACPowerValue)
        }

        if let ttf = desc[kIOPSTimeToFullChargeKey] as? Int, ttf >= 0 {
            data.timeToFull = ttf
        }
        if let tte = desc[kIOPSTimeToEmptyKey] as? Int, tte >= 0 {
            data.timeToEmpty = tte
        }

        return data
    }
}

// MARK: - IORegistry (low-level, richer data)

extension BatteryReader {

    struct RegistryData {
        var currentPercent: Int?
        var rawPercent: Int?
        var maxCapacity: Int?
        var designCapacity: Int?
        var cycleCount: Int?
        var isCharging: Bool?
        var isACConnected: Bool?
        var temperatureCentidegrees: Int?
        var voltageMV: Int?
        var amperageMA: Int?
        var manufactureDate: Date?
        var adapterWatts: Double?
        var adapterName: String?
        var adapterDescription: String?
        var adapterVoltage: Double?
        var adapterAmperage: Double?
    }

    func readFromIORegistry() -> RegistryData {
        var data = RegistryData()

        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceNameMatching("AppleSmartBattery")
        )
        guard service != IO_OBJECT_NULL else { return data }
        defer { IOObjectRelease(service) }

        func intValue(_ key: String) -> Int? {
            let ref = IORegistryEntryCreateCFProperty(service, key as CFString, nil, 0)
            return ref?.takeRetainedValue() as? Int
        }

        func boolValue(_ key: String) -> Bool? {
            let ref = IORegistryEntryCreateCFProperty(service, key as CFString, nil, 0)
            return ref?.takeRetainedValue() as? Bool
        }

        // Prefer raw capacity values
        data.maxCapacity = intValue("AppleRawMaxCapacity") ?? intValue("MaxCapacity")
        data.designCapacity = intValue("DesignCapacity")
        data.cycleCount = intValue("CycleCount")
        data.isCharging = boolValue("IsCharging")
        data.isACConnected = boolValue("ExternalConnected")
        data.temperatureCentidegrees = intValue("Temperature")
        data.voltageMV = intValue("Voltage")
        data.amperageMA = intValue("InstantAmperage")

        // macOS-smoothed percent
        data.currentPercent = intValue("CurrentCapacity")

        // Raw hardware percent from raw capacity values
        if let rawCurrent = intValue("AppleRawCurrentCapacity"),
           let rawMax = intValue("AppleRawMaxCapacity"), rawMax > 0 {
            data.rawPercent = Int(Double(rawCurrent) / Double(rawMax) * 100.0)
        }

        // Adapter details dictionary
        if let adapterRef = IORegistryEntryCreateCFProperty(service, "AdapterDetails" as CFString, nil, 0),
           let adapterDict = adapterRef.takeRetainedValue() as? [String: Any] {
            if let watts = adapterDict["Watts"] as? Int, watts > 0 {
                data.adapterWatts = Double(watts)
            }
            data.adapterName = adapterDict["Name"] as? String
            data.adapterDescription = adapterDict["Description"] as? String
            if let adapterMV = adapterDict["AdapterVoltage"] as? Int, adapterMV > 0 {
                data.adapterVoltage = Double(adapterMV) / 1000.0
            }
            if let adapterMA = adapterDict["Current"] as? Int, adapterMA > 0 {
                data.adapterAmperage = Double(adapterMA) / 1000.0
            }
        }

        // ManufactureDate: 16-bit bitfield
        if let mfgDate = intValue("ManufactureDate") {
            let day = mfgDate & 0x1F
            let month = (mfgDate >> 5) & 0xF
            let year = (mfgDate >> 9) + 1980
            var components = DateComponents()
            components.year = year
            components.month = month
            components.day = day
            data.manufactureDate = Calendar.current.date(from: components)
        }

        return data
    }

    /// Get all available IORegistry properties for AppleSmartBattery.
    /// Useful for diagnostics.
    public func allRegistryProperties() -> [String: Any] {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceNameMatching("AppleSmartBattery")
        )
        guard service != IO_OBJECT_NULL else { return [:] }
        defer { IOObjectRelease(service) }

        var props: Unmanaged<CFMutableDictionary>?
        let result = IORegistryEntryCreateCFProperties(service, &props, nil, 0)
        guard result == kIOReturnSuccess, let dict = props?.takeRetainedValue() as? [String: Any] else {
            return [:]
        }
        return dict
    }
}
