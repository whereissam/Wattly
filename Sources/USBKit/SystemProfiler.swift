import Foundation

/// Abstraction over `system_profiler` so parsers can be tested without shelling out.
public protocol SystemProfiling: Sendable {
    /// Returns the raw JSON produced by `system_profiler -json <dataType>`, or `nil` on any failure.
    func json(dataType: String) -> Data?
}

/// Runs the real `/usr/sbin/system_profiler` binary. Degrades gracefully: any failure
/// (missing binary, non-zero exit, empty output) yields `nil` rather than throwing.
/// No timeout is enforced — the call blocks until `system_profiler` exits, so callers
/// must invoke it off the main thread.
public struct SystemProfilerRunner: SystemProfiling {
    public init() {}

    public func json(dataType: String) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["-json", dataType]

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = Pipe()

        do {
            try process.run()
        } catch {
            return nil
        }

        let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0, !data.isEmpty else { return nil }
        return data
    }
}

/// Parses `SPThunderboltDataType` JSON into a receptacle-number → link-speed map.
public enum ThunderboltTopologyParser {
    public static func speedByReceptacle(_ data: Data) -> [Int: String] {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any],
              let buses = root["SPThunderboltDataType"] as? [[String: Any]] else {
            return [:]
        }

        var result: [Int: String] = [:]
        for bus in buses {
            walk(bus, into: &result)
        }
        return result
    }

    private static func walk(_ node: [String: Any], into result: inout [Int: String]) {
        for (key, value) in node {
            if key.hasPrefix("receptacle_"), key.hasSuffix("_tag"),
               let receptacle = value as? [String: Any] {
                let speed = receptacle["current_speed_key"] as? String
                let receptacleNumber = (receptacle["receptacle_id_key"] as? String).flatMap(Int.init)
                if let receptacleNumber, let speed {
                    result[receptacleNumber] = speed
                }
            }
        }

        if let children = node["_items"] as? [[String: Any]] {
            for child in children {
                walk(child, into: &result)
            }
        }
    }
}

/// Parses `SPUSBDataType` JSON into the `ConnectedDevice` tree (buses → hubs → devices).
public enum USBDeviceTreeParser {
    public static func devices(_ data: Data) -> [ConnectedDevice] {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any],
              let items = root["SPUSBDataType"] as? [[String: Any]] else {
            return []
        }
        return items.map(makeDevice)
    }

    private static func makeDevice(_ node: [String: Any]) -> ConnectedDevice {
        let name = node["_name"] as? String ?? ""
        let manufacturer = node["manufacturer"] as? String
        let vendorID = (node["vendor_id"] as? String).flatMap(parseVendorID)
        let speed = (node["speed"] as? String) ?? (node["device_speed"] as? String)
        let children = (node["_items"] as? [[String: Any]])?.map(makeDevice) ?? []

        return ConnectedDevice(
            name: name,
            manufacturer: manufacturer,
            vendorID: vendorID,
            negotiatedSpeed: speed,
            children: children
        )
    }

    /// Parses strings like `"0x05e3  (Genesys Logic, Inc.)"` into `1507`, or `nil` for
    /// symbolic values like `"apple_vendor_id"` that carry no embedded hex.
    private static func parseVendorID(_ raw: String) -> Int? {
        guard let range = raw.range(of: "0x[0-9a-fA-F]+", options: .regularExpression) else {
            return nil
        }
        let hex = raw[range].dropFirst(2)
        return Int(hex, radix: 16)
    }
}
