import Foundation

/// Parsed `AppleHPMInterface` port node.
public struct HPMPort: Sendable {
    public let portNumber: Int
    public let name: String
    public let transports: [String]
    public let hasEMarker: Bool
    public let isOptical: Bool
    public let superSpeedActive: Bool
    public let connectionActive: Bool
    public let plugOrientation: Int
}

/// Parsed PD power capability for one port.
public struct PortPower: Sendable {
    public let portNumber: Int
    public let maxPowerWatts: Int?
    public let profiles: [PowerProfile]
}

/// Parses raw IORegistry dictionaries into capability pieces. Pure — no IOKit here.
public enum USBRegistryParser {
    public static func parseHPM(_ node: [String: Any]) -> HPMPort? {
        let name = (node["Description"] as? String) ?? (node["PortDescription"] as? String) ?? ""
        guard let portNumber = portNumber(fromDescription: name) else { return nil }

        return HPMPort(
            portNumber: portNumber,
            name: name,
            transports: (node["TransportsSupported"] as? [String]) ?? [],
            hasEMarker: boolValue(node["ActiveCable"]),
            isOptical: boolValue(node["OpticalCable"]),
            superSpeedActive: boolValue(node["IOAccessoryUSBSuperSpeedActive"]),
            connectionActive: boolValue(node["ConnectionActive"]),
            plugOrientation: intValue(node["PlugOrientation"]) ?? 0
        )
    }

    public static func parsePowerSources(_ nodes: [[String: Any]]) -> [Int: PortPower] {
        var profilesByPort: [Int: [PowerProfile]] = [:]
        var maxMilliwattsByPort: [Int: Int] = [:]

        for node in nodes {
            guard let port = intValue(node["ParentBuiltInPortNumber"]),
                  let options = node["PowerSourceOptions"] as? [[String: Any]] else { continue }

            for option in options {
                let mv = intValue(option["Voltage (mV)"]) ?? 0
                let ma = intValue(option["Max Current (mA)"]) ?? 0
                if mv > 0 || ma > 0 {
                    profilesByPort[port, default: []].append(
                        PowerProfile(voltageMillivolts: mv, currentMilliamps: ma))
                }
                if let mw = intValue(option["Max Power (mW)"]) {
                    maxMilliwattsByPort[port] = max(maxMilliwattsByPort[port] ?? 0, mw)
                }
            }
        }

        var result: [Int: PortPower] = [:]
        for port in Set(profilesByPort.keys).union(maxMilliwattsByPort.keys) {
            let watts = maxMilliwattsByPort[port].map { $0 / 1000 }
            result[port] = PortPower(portNumber: port,
                                     maxPowerWatts: watts,
                                     profiles: profilesByPort[port] ?? [])
        }
        return result
    }

    // MARK: - Helpers

    /// Extracts N from a "Port-USB-C@N" style description.
    public static func portNumber(fromDescription description: String) -> Int? {
        guard let atIndex = description.lastIndex(of: "@") else { return nil }
        let suffix = description[description.index(after: atIndex)...]
        let digits = suffix.prefix { $0.isNumber }
        return Int(digits)
    }

    /// Registry booleans arrive as CFBoolean → `Bool` or `NSNumber`; normalize both.
    public static func boolValue(_ any: Any?) -> Bool {
        if let b = any as? Bool { return b }
        if let n = any as? NSNumber { return n.boolValue }
        return false
    }

    public static func intValue(_ any: Any?) -> Int? {
        if let i = any as? Int { return i }
        if let n = any as? NSNumber { return n.intValue }
        return nil
    }
}
