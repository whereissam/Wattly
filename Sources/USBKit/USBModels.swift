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

    public var id: Int { portNumber }

    public init(portNumber: Int, name: String, plugOrientation: Int,
                connectionActive: Bool, cable: CableCapability?, device: ConnectedDevice?) {
        self.portNumber = portNumber
        self.name = name
        self.plugOrientation = plugOrientation
        self.connectionActive = connectionActive
        self.cable = cable
        self.device = device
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

    public init(maxPowerWatts: Int?, pdProfiles: [PowerProfile], dataSpeed: DataSpeed,
                supportsThunderbolt: Bool, supportsDisplayPort: Bool,
                hasEMarker: Bool, isOptical: Bool) {
        self.maxPowerWatts = maxPowerWatts
        self.pdProfiles = pdProfiles
        self.dataSpeed = dataSpeed
        self.supportsThunderbolt = supportsThunderbolt
        self.supportsDisplayPort = supportsDisplayPort
        self.hasEMarker = hasEMarker
        self.isOptical = isOptical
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
    case thunderbolt120
    case unknown

    public var displayName: String {
        switch self {
        case .usb2: return "USB 2.0 (480 Mbps)"
        case .usb5Gbps: return "5 Gbps"
        case .usb10Gbps: return "10 Gbps"
        case .thunderbolt40: return "Thunderbolt / USB4 (40 Gbps)"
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

    public init(name: String, vendor: String?, negotiatedSpeed: String?) {
        self.name = name
        self.vendor = vendor
        self.negotiatedSpeed = negotiatedSpeed
    }
}
