import Foundation

/// One physical USB-C port and whatever is currently plugged into it.
public struct USBPortStatus: Sendable, Identifiable {
    public let portNumber: Int
    public let name: String
    public let plugOrientation: Int
    public let connectionActive: Bool
    /// Capability of the connected cable, or `nil` when nothing is plugged in.
    public let cable: CableCapability?
    /// Connected device identity, or `nil` for cable-only / charger connections.
    public let device: ConnectedDevice?
    /// One-line plain-English summary of what's plugged into this port.
    public let headline: String
    /// Charger identity/negotiation info, when a power source is attached.
    public let charger: ChargerInfo?
    /// Full chain of devices/hubs hanging off this port.
    public let deviceTree: [ConnectedDevice]
    public let diagnostics: [Diagnostic]
    public let trustSignals: [TrustSignal]

    public var id: Int { portNumber }

    public init(portNumber: Int, name: String, plugOrientation: Int,
                connectionActive: Bool, cable: CableCapability?, device: ConnectedDevice?,
                headline: String = "", charger: ChargerInfo? = nil,
                deviceTree: [ConnectedDevice] = [], diagnostics: [Diagnostic] = [],
                trustSignals: [TrustSignal] = []) {
        self.portNumber = portNumber
        self.name = name
        self.plugOrientation = plugOrientation
        self.connectionActive = connectionActive
        self.cable = cable
        self.device = device
        self.headline = headline
        self.charger = charger
        self.deviceTree = deviceTree
        self.diagnostics = diagnostics
        self.trustSignals = trustSignals
    }
}

/// What a connected USB-C cable can carry.
public struct CableCapability: Sendable {
    /// Max charging power in watts from the port's PD profiles; `nil` when unreadable.
    public let maxPowerWatts: Int?
    public let pdProfiles: [PowerProfile]
    public let dataSpeed: DataSpeed
    public let supportsThunderbolt: Bool
    public let supportsDisplayPort: Bool
    /// True when the cable carries an e-marker identification chip (`ActiveCable`).
    public let hasEMarker: Bool
    public let isOptical: Bool
    /// Decoded e-marker chip contents, when readable.
    public let eMarker: CableEMarker?

    public init(maxPowerWatts: Int?, pdProfiles: [PowerProfile], dataSpeed: DataSpeed,
                supportsThunderbolt: Bool, supportsDisplayPort: Bool,
                hasEMarker: Bool, isOptical: Bool, eMarker: CableEMarker? = nil) {
        self.maxPowerWatts = maxPowerWatts
        self.pdProfiles = pdProfiles
        self.dataSpeed = dataSpeed
        self.supportsThunderbolt = supportsThunderbolt
        self.supportsDisplayPort = supportsDisplayPort
        self.hasEMarker = hasEMarker
        self.isOptical = isOptical
        self.eMarker = eMarker
    }
}

/// A single USB Power Delivery profile (a fixed voltage/current the port advertises).
public struct PowerProfile: Sendable {
    public let voltageMillivolts: Int
    public let currentMilliamps: Int

    /// Whole watts (mV * mA / 1_000_000).
    public var watts: Int { voltageMillivolts * currentMilliamps / 1_000_000 }

    public init(voltageMillivolts: Int, currentMilliamps: Int) {
        self.voltageMillivolts = voltageMillivolts
        self.currentMilliamps = currentMilliamps
    }
}

/// Data speed a cable/port can move, in human terms.
public enum DataSpeed: Sendable {
    case usb2
    case usb5Gbps
    case usb10Gbps
    case thunderbolt40
    case usb4Gen3_40
    case usb4Gen4_80
    case thunderbolt120
    case unknown

    public var displayName: String {
        switch self {
        case .usb2: return "USB 2.0 (480 Mbps)"
        case .usb5Gbps: return "5 Gbps"
        case .usb10Gbps: return "10 Gbps"
        case .thunderbolt40: return "Thunderbolt / USB4 (40 Gbps)"
        case .usb4Gen3_40: return "USB4 Gen 3 (40 Gbps)"
        case .usb4Gen4_80: return "USB4 Gen 4 (80 Gbps)"
        case .thunderbolt120: return "Thunderbolt 5 (up to 120 Gbps)"
        case .unknown: return "Unknown"
        }
    }
}

/// Identity of a device connected through the cable.
public struct ConnectedDevice: Sendable {
    public let name: String
    public let vendor: String?
    public let negotiatedSpeed: String?
    public let manufacturer: String?
    public let vendorID: Int?
    /// Devices hanging off this one (e.g. through a hub).
    public let children: [ConnectedDevice]

    public init(name: String, vendor: String? = nil, manufacturer: String? = nil,
                vendorID: Int? = nil, negotiatedSpeed: String? = nil, children: [ConnectedDevice] = []) {
        self.name = name
        self.vendor = vendor
        self.negotiatedSpeed = negotiatedSpeed
        self.manufacturer = manufacturer
        self.vendorID = vendorID
        self.children = children
    }
}

/// Decoded contents of a USB-C cable's e-marker identification chip.
public struct CableEMarker: Sendable {
    public let vendorID: Int
    public let productID: Int
    public let vendorName: String?      // nil ⇒ show "Unregistered"
    public let productType: String?     // e.g. "Passive Cable"
    public let rawVDO: UInt32?
    public let ratedCurrentAmps: Int?
    public let ratedMaxVolts: Int?
    public let ratedWatts: Int?
    public let isActive: Bool
    public init(vendorID: Int, productID: Int, vendorName: String?, productType: String?,
                rawVDO: UInt32?, ratedCurrentAmps: Int?, ratedMaxVolts: Int?, ratedWatts: Int?, isActive: Bool) {
        self.vendorID = vendorID; self.productID = productID; self.vendorName = vendorName
        self.productType = productType; self.rawVDO = rawVDO; self.ratedCurrentAmps = ratedCurrentAmps
        self.ratedMaxVolts = ratedMaxVolts; self.ratedWatts = ratedWatts; self.isActive = isActive
    }
}

/// Charger identity and negotiation info for a power source attached to a port.
public struct ChargerInfo: Sendable {
    public let systemReportedWatts: Int?
    public let profiles: [PowerProfile]
    public let activeProfileIndex: Int?
    public init(systemReportedWatts: Int?, profiles: [PowerProfile], activeProfileIndex: Int?) {
        self.systemReportedWatts = systemReportedWatts; self.profiles = profiles; self.activeProfileIndex = activeProfileIndex
    }
}

/// A single plain-English diagnostic finding about a port's current state.
public struct Diagnostic: Sendable, Identifiable {
    public enum Kind: Sendable { case charging, speed, display }
    public enum Severity: Sendable { case good, info, warning }
    public let id = UUID()
    public let kind: Kind
    public let severity: Severity
    public let title: String
    public let detail: String
    public init(kind: Kind, severity: Severity, title: String, detail: String) {
        self.kind = kind; self.severity = severity; self.title = title; self.detail = detail
    }
}

/// A trust/authenticity finding about a connected cable, charger, or device.
public struct TrustSignal: Sendable, Identifiable {
    public enum Severity: Sendable { case info, warning }
    public let id = UUID()
    public let severity: Severity
    public let title: String
    public let detail: String
    public init(severity: Severity, title: String, detail: String) {
        self.severity = severity; self.title = title; self.detail = detail
    }
}
