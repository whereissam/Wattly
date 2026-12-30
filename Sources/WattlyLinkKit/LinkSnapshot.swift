import Foundation

/// What a Mac running Wattly shares with the iPhone app: its own battery and
/// adapter, and every USB-C port with the cable, charger and devices on it.
/// Plain Codable values so the iPhone build never touches IOKit.
public struct LinkSnapshot: Codable, Sendable, Equatable {
    public static let currentVersion = 1

    public var version: Int
    public var macName: String
    public var timestamp: Date
    public var battery: LinkBattery?
    public var adapter: LinkAdapter?
    public var ports: [LinkPort]
    /// iPhones/iPads plugged into the Mac by USB, with their measured battery data.
    /// Optional so older Macs' snapshots still decode.
    public var phones: [LinkPhone]?
    /// False when the Mac lacks libimobiledevice, so the phone can say how to fix it.
    public var phoneToolsInstalled: Bool?

    public init(version: Int = LinkSnapshot.currentVersion, macName: String, timestamp: Date,
                battery: LinkBattery?, adapter: LinkAdapter?, ports: [LinkPort],
                phones: [LinkPhone]? = nil, phoneToolsInstalled: Bool? = nil) {
        self.version = version; self.macName = macName; self.timestamp = timestamp
        self.battery = battery; self.adapter = adapter; self.ports = ports
        self.phones = phones; self.phoneToolsInstalled = phoneToolsInstalled
    }

    /// The port an iPhone/iPad is plugged into, if any — the cable the phone is charging through.
    public var phonePort: LinkPort? {
        ports.first { port in port.devices.contains { LinkSnapshot.isApplePhone($0) } }
    }

    static func isApplePhone(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.contains("iphone") || n.contains("ipad")
    }
}

public struct LinkBattery: Codable, Sendable, Equatable {
    public var percent: Int
    public var isCharging: Bool
    public var isACConnected: Bool
    public var voltage: Double
    /// mA, negative while discharging.
    public var amperage: Double
    public var temperatureC: Double
    public var cycleCount: Int
    public var healthPercent: Double
    public var timeToFullMinutes: Int?

    public init(percent: Int, isCharging: Bool, isACConnected: Bool, voltage: Double, amperage: Double,
                temperatureC: Double, cycleCount: Int, healthPercent: Double, timeToFullMinutes: Int?) {
        self.percent = percent; self.isCharging = isCharging; self.isACConnected = isACConnected
        self.voltage = voltage; self.amperage = amperage; self.temperatureC = temperatureC
        self.cycleCount = cycleCount; self.healthPercent = healthPercent; self.timeToFullMinutes = timeToFullMinutes
    }

    /// Battery-side power in watts; positive = charging.
    public var watts: Double { voltage * amperage / 1000 }
}

public struct LinkAdapter: Codable, Sendable, Equatable {
    public var name: String?
    public var ratedWatts: Double?
    public var volts: Double?
    public var amps: Double?
    /// Measured DC-in power (SMC), when readable.
    public var inputWatts: Double?
    /// Whole-system power draw (SMC), when readable.
    public var systemWatts: Double?

    public init(name: String?, ratedWatts: Double?, volts: Double?, amps: Double?, inputWatts: Double?, systemWatts: Double?) {
        self.name = name; self.ratedWatts = ratedWatts; self.volts = volts; self.amps = amps
        self.inputWatts = inputWatts; self.systemWatts = systemWatts
    }
}

public struct LinkPort: Codable, Sendable, Equatable, Identifiable {
    public var number: Int
    public var name: String
    public var active: Bool
    public var headline: String
    public var cable: LinkCable?
    public var charger: LinkCharger?
    /// Names of devices on this port, flattened from the device tree.
    public var devices: [String]
    public var notes: [LinkNote]

    public var id: Int { number }

    public init(number: Int, name: String, active: Bool, headline: String, cable: LinkCable?,
                charger: LinkCharger?, devices: [String], notes: [LinkNote]) {
        self.number = number; self.name = name; self.active = active; self.headline = headline
        self.cable = cable; self.charger = charger; self.devices = devices; self.notes = notes
    }
}

public struct LinkCable: Codable, Sendable, Equatable {
    public var maxWatts: Int?
    public var dataSpeed: String
    public var thunderbolt: Bool
    public var displayPort: Bool
    public var hasEMarker: Bool
    public var optical: Bool
    public var vendor: String?
    public var productType: String?
    public var ratedWatts: Int?
    public var ratedVolts: Int?
    public var ratedAmps: Int?

    public init(maxWatts: Int?, dataSpeed: String, thunderbolt: Bool, displayPort: Bool, hasEMarker: Bool,
                optical: Bool, vendor: String?, productType: String?, ratedWatts: Int?, ratedVolts: Int?, ratedAmps: Int?) {
        self.maxWatts = maxWatts; self.dataSpeed = dataSpeed; self.thunderbolt = thunderbolt
        self.displayPort = displayPort; self.hasEMarker = hasEMarker; self.optical = optical
        self.vendor = vendor; self.productType = productType
        self.ratedWatts = ratedWatts; self.ratedVolts = ratedVolts; self.ratedAmps = ratedAmps
    }
}

public struct LinkCharger: Codable, Sendable, Equatable {
    public var reportedWatts: Int?
    public var profiles: [LinkPDO]
    public var activeIndex: Int?

    public init(reportedWatts: Int?, profiles: [LinkPDO], activeIndex: Int?) {
        self.reportedWatts = reportedWatts; self.profiles = profiles; self.activeIndex = activeIndex
    }
}

/// One USB-PD power profile.
public struct LinkPDO: Codable, Sendable, Equatable {
    public var millivolts: Int
    public var milliamps: Int
    public var watts: Double { Double(millivolts) * Double(milliamps) / 1_000_000 }

    public init(millivolts: Int, milliamps: Int) { self.millivolts = millivolts; self.milliamps = milliamps }
}

public struct LinkNote: Codable, Sendable, Equatable {
    public enum Severity: String, Codable, Sendable { case good, info, warning }
    public var severity: Severity
    public var title: String
    public var detail: String

    public init(severity: Severity, title: String, detail: String) {
        self.severity = severity; self.title = title; self.detail = detail
    }
}

/// A phone's own battery report, read by the Mac over USB. Measured, not estimated.
public struct LinkPhone: Codable, Sendable, Equatable {
    public var name: String
    public var productType: String?
    public var percent: Int
    public var isCharging: Bool
    public var externalConnected: Bool
    public var voltageMillivolts: Int
    /// mA, positive = charging.
    public var amperageMilliamps: Int
    /// Phone telemetry in mW: from the charger, into the battery, used by the phone.
    public var powerInMilliwatts: Int?
    public var batteryPowerMilliwatts: Int?
    public var systemLoadMilliwatts: Int?
    public var temperatureC: Double?
    public var cycleCount: Int?
    public var designCapacityMah: Int?
    public var fullCapacityMah: Int?
    public var minutesToFull: Int?
    public var adapterWatts: Int?
    public var adapterMillivolts: Int?
    public var adapterMaxMilliamps: Int?
    public var adapterDescription: String?
    public var adapterIsWireless: Bool
    public var adapterOffers: [LinkPDO]
    public var slowChargingReason: Int
    public var notChargingReason: Int
    public var secondsThermallyLimited: Int

    public init(name: String, productType: String?, percent: Int, isCharging: Bool, externalConnected: Bool,
                voltageMillivolts: Int, amperageMilliamps: Int, powerInMilliwatts: Int?, batteryPowerMilliwatts: Int?,
                systemLoadMilliwatts: Int?, temperatureC: Double?, cycleCount: Int?, designCapacityMah: Int?,
                fullCapacityMah: Int?, minutesToFull: Int?, adapterWatts: Int?, adapterMillivolts: Int?,
                adapterMaxMilliamps: Int?, adapterDescription: String?, adapterIsWireless: Bool,
                adapterOffers: [LinkPDO], slowChargingReason: Int, notChargingReason: Int, secondsThermallyLimited: Int) {
        self.name = name; self.productType = productType; self.percent = percent; self.isCharging = isCharging
        self.externalConnected = externalConnected; self.voltageMillivolts = voltageMillivolts
        self.amperageMilliamps = amperageMilliamps; self.powerInMilliwatts = powerInMilliwatts
        self.batteryPowerMilliwatts = batteryPowerMilliwatts; self.systemLoadMilliwatts = systemLoadMilliwatts
        self.temperatureC = temperatureC; self.cycleCount = cycleCount; self.designCapacityMah = designCapacityMah
        self.fullCapacityMah = fullCapacityMah; self.minutesToFull = minutesToFull; self.adapterWatts = adapterWatts
        self.adapterMillivolts = adapterMillivolts; self.adapterMaxMilliamps = adapterMaxMilliamps
        self.adapterDescription = adapterDescription; self.adapterIsWireless = adapterIsWireless
        self.adapterOffers = adapterOffers; self.slowChargingReason = slowChargingReason
        self.notChargingReason = notChargingReason; self.secondsThermallyLimited = secondsThermallyLimited
    }

    /// Battery-side watts, V × I.
    public var batteryWatts: Double { Double(voltageMillivolts) * Double(amperageMilliamps) / 1_000_000 }
    /// Power the phone draws from the charger, when the phone reports it.
    public var chargerWatts: Double? { powerInMilliwatts.map { Double($0) / 1000 } }
    public var phoneUseWatts: Double? { systemLoadMilliwatts.map { Double($0) / 1000 } }
    public var healthPercent: Double? {
        guard let full = fullCapacityMah, let design = designCapacityMah, design > 0 else { return nil }
        return Double(full) / Double(design) * 100
    }
}
