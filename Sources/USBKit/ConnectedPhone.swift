import Foundation

/// Battery report of an iPhone/iPad plugged into this Mac by USB, read from the
/// device's own `AppleSmartBattery` registry entry through the lockdown
/// diagnostics relay (libimobiledevice's `idevicediagnostics`). These are the
/// phone's measured numbers, which iOS never gives to apps on the phone itself.
public struct ConnectedPhoneBattery: Sendable, Equatable {
    public var name: String
    public var productType: String?
    public var percent: Int
    public var isCharging: Bool
    public var externalConnected: Bool
    public var fullyCharged: Bool
    /// Battery voltage in mV.
    public var voltageMillivolts: Int
    /// Battery current in mA, positive = charging.
    public var amperageMilliamps: Int
    /// Phone's own telemetry, mW: power drawn from the charger, into the battery, and used by the phone.
    public var powerInMilliwatts: Int?
    public var batteryPowerMilliwatts: Int?
    public var systemLoadMilliwatts: Int?
    public var temperatureC: Double?
    public var cycleCount: Int?
    public var designCapacityMah: Int?
    /// Capacity used for battery health (NominalChargeCapacity, else AppleRawMaxCapacity).
    public var fullCapacityMah: Int?
    public var minutesToFull: Int?
    public var adapter: PhoneAdapter?
    /// Non-zero when iOS slowed or stopped charging (codes are Apple-internal).
    public var slowChargingReason: Int
    public var notChargingReason: Int
    public var secondsThermallyLimited: Int

    /// Battery-side watts from voltage × current.
    public var batteryWatts: Double { Double(voltageMillivolts) * Double(amperageMilliamps) / 1_000_000 }

    public var healthPercent: Double? {
        guard let full = fullCapacityMah, let design = designCapacityMah, design > 0 else { return nil }
        return Double(full) / Double(design) * 100
    }
}

/// The charger as the phone negotiated it.
public struct PhoneAdapter: Sendable, Equatable {
    public var watts: Int?
    public var millivolts: Int?
    public var maxMilliamps: Int?
    public var description: String?
    public var isWireless: Bool
    /// Voltage/current offers the phone saw (USB-PD / HVC menu).
    public var offers: [PowerProfile]
}

/// Pure parser for `idevicediagnostics ioregentry AppleSmartBattery` output.
public enum PhoneBatteryParser {
    public static func parse(_ plist: Data, name: String, productType: String?) -> ConnectedPhoneBattery? {
        guard let root = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any],
              let r = root["IORegistry"] as? [String: Any],
              let percent = int(r["CurrentCapacity"]),
              let voltage = int(r["Voltage"]) ?? int(r["AppleRawBatteryVoltage"]) else { return nil }
        let battery = r["BatteryData"] as? [String: Any] ?? [:]
        let charger = r["ChargerData"] as? [String: Any] ?? [:]
        let telemetry = r["PowerTelemetryData"] as? [String: Any] ?? [:]
        let isCharging = bool(r["IsCharging"]) ?? bool(charger["IsCharging"]) ?? false
        let external = bool(r["ExternalConnected"]) ?? false
        let timeRemaining = int(r["TimeRemaining"])

        var adapter: PhoneAdapter?
        if external, let a = r["AdapterDetails"] as? [String: Any] {
            let menu = (a["UsbHvcMenu"] as? [[String: Any]] ?? []).compactMap { m -> PowerProfile? in
                guard let v = int(m["MaxVoltage"]), let c = int(m["MaxCurrent"]) else { return nil }
                return PowerProfile(voltageMillivolts: v, currentMilliamps: c)
            }
            adapter = PhoneAdapter(watts: int(a["Watts"]).flatMap { $0 > 0 ? $0 : nil },
                                   millivolts: int(a["AdapterVoltage"]), maxMilliamps: int(a["Current"]),
                                   description: (a["Description"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                                   isWireless: bool(a["IsWireless"]) ?? false, offers: menu)
        }

        return ConnectedPhoneBattery(
            name: name, productType: productType, percent: percent, isCharging: isCharging,
            externalConnected: external, fullyCharged: bool(r["FullyCharged"]) ?? false,
            voltageMillivolts: voltage,
            amperageMilliamps: int(r["InstantAmperage"]) ?? int(r["Amperage"]) ?? 0,
            powerInMilliwatts: external ? int(telemetry["SystemPowerIn"]) : nil,
            batteryPowerMilliwatts: int(telemetry["BatteryPower"]),
            systemLoadMilliwatts: int(telemetry["SystemLoad"]),
            temperatureC: int(r["Temperature"]).map { Double($0) / 100 },
            cycleCount: int(r["CycleCount"]),
            designCapacityMah: int(battery["DesignCapacity"]) ?? int(r["DesignCapacity"]),
            fullCapacityMah: int(battery["NominalChargeCapacity"]) ?? int(battery["AppleRawMaxCapacity"]),
            minutesToFull: isCharging ? timeRemaining.flatMap { $0 > 0 && $0 < 65535 ? $0 : nil } : nil,
            adapter: adapter,
            slowChargingReason: int(charger["SlowChargingReason"]) ?? 0,
            notChargingReason: int(charger["NotChargingReason"]) ?? 0,
            secondsThermallyLimited: int(charger["TimeChargingThermallyLimited"]) ?? 0)
    }

    private static func int(_ v: Any?) -> Int? {
        switch v {
        case let n as Int: return n
        case let n as NSNumber: return n.intValue
        default: return nil
        }
    }

    private static func bool(_ v: Any?) -> Bool? {
        switch v {
        case let b as Bool: return b
        case let n as NSNumber: return n.boolValue
        default: return nil
        }
    }
}

/// Finds USB-connected iPhones/iPads and reads their batteries with libimobiledevice
/// (`brew install libimobiledevice`). Nothing is read when the tools are missing.
public final class ConnectedPhoneReader: @unchecked Sendable {
    private static let searchPaths = ["/opt/homebrew/bin", "/usr/local/bin"]
    private let lock = NSLock()
    /// DeviceName/ProductType per UDID; they don't change while plugged in.
    private var identity: [String: (name: String, type: String?)] = [:]

    public init() {}

    public static var toolsInstalled: Bool { tool("idevicediagnostics") != nil && tool("idevice_id") != nil }

    /// Blocking; call off the main thread.
    public func read() -> [ConnectedPhoneBattery] {
        guard let list = Self.run("idevice_id", ["-l"]) else { return [] }
        let udids = String(decoding: list, as: UTF8.self).split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return udids.compactMap { udid in
            guard let plist = Self.run("idevicediagnostics", ["-u", udid, "ioregentry", "AppleSmartBattery"]) else { return nil }
            let id = identityFor(udid)
            return PhoneBatteryParser.parse(plist, name: id.name, productType: id.type)
        }
    }

    private func identityFor(_ udid: String) -> (name: String, type: String?) {
        lock.lock()
        if let cached = identity[udid] { lock.unlock(); return cached }
        lock.unlock()
        func info(_ key: String) -> String? {
            Self.run("ideviceinfo", ["-u", udid, "-k", key]).map {
                String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            }.flatMap { $0.isEmpty ? nil : $0 }
        }
        let value = (name: info("DeviceName") ?? "iPhone", type: info("ProductType"))
        lock.lock(); identity[udid] = value; lock.unlock()
        return value
    }

    private static func tool(_ name: String) -> URL? {
        searchPaths.map { URL(fileURLWithPath: $0).appendingPathComponent(name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// Runs a tool with a 5 s timeout; nil on any failure.
    private static func run(_ name: String, _ args: [String]) -> Data? {
        guard let url = tool(name) else { return nil }
        let p = Process()
        p.executableURL = url
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        let timer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: timer)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        timer.cancel()
        guard p.terminationStatus == 0, !data.isEmpty else { return nil }
        return data
    }
}

extension PowerProfile: Equatable {
    public static func == (a: PowerProfile, b: PowerProfile) -> Bool {
        a.voltageMillivolts == b.voltageMillivolts && a.currentMilliamps == b.currentMilliamps
    }
}
