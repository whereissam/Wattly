// Fan + temperature-sensor capability detection.
// Ported/adapted from smctl (https://github.com/leaperone/smctl), MIT License.
// Copyright (c) leaperone. See THIRD_PARTY_NOTICES.md.

import Foundation
import SMCKit

/// Probes the SMC to discover controllable fans and readable temperature sensors.
/// On a fanless Mac (MacBook Air) this returns zero fans, so callers can degrade
/// gracefully instead of attempting unsupported writes.
public struct FanCapabilityDetector: Sendable {
    public var temperatureCandidates: [String]

    public init(temperatureCandidates: [String] = FanCapabilityDetector.defaultTemperatureCandidates) {
        self.temperatureCandidates = temperatureCandidates
    }

    public func detect(using backend: SMCBackend) -> FanCapabilities {
        FanCapabilities(
            fans: detectFans(using: backend),
            ftstAvailable: probe("Ftst", using: backend),
            temperatureKeys: probe(temperatureCandidates, using: backend)
        )
    }

    private func detectFans(using backend: SMCBackend) -> [FanCapability] {
        let fanCount = readFanCount(using: backend) ?? probeFanCount(using: backend)
        guard fanCount > 0 else { return [] }

        return (0..<fanCount).compactMap { index in
            let actual = "F\(index)Ac"
            guard probe(actual, using: backend) else { return nil }

            let modeKey = ["F\(index)Md", "F\(index)md"].first { probe($0, using: backend) }
            return FanCapability(
                index: index,
                actualKey: actual,
                targetKey: "F\(index)Tg",
                minimumKey: "F\(index)Mn",
                maximumKey: "F\(index)Mx",
                modeKey: modeKey
            )
        }
    }

    private func readFanCount(using backend: SMCBackend) -> Int? {
        guard
            let value = try? backend.readValue("FNum"),
            let count = value.decoded?.doubleValue
        else {
            return nil
        }
        return max(0, Int(count))
    }

    private func probeFanCount(using backend: SMCBackend) -> Int {
        var count = 0
        for index in 0..<8 where probe("F\(index)Ac", using: backend) {
            count = index + 1
        }
        return count
    }

    private func probe(_ keys: [String], using backend: SMCBackend) -> [String] {
        stableUnique(keys).filter { probe($0, using: backend) }
    }

    private func probe(_ key: String, using backend: SMCBackend) -> Bool {
        (try? backend.readKeyInfo(key)) != nil
    }

    private func stableUnique(_ keys: [String]) -> [String] {
        var seen = Set<String>()
        return keys.filter { seen.insert($0).inserted }
    }

    public static var defaultTemperatureCandidates: [String] {
        let prefixes = ["Tp", "Tg", "TC", "Ts"]
        let numeric = prefixes.flatMap { prefix in
            (0...39).map { "\(prefix)\(String(format: "%02d", $0))" }
        }
        let commonSuffixes = ["0P", "1P", "2P", "3P", "0p", "0C", "0D", "0E", "0F", "0H", "0M"]
        let common = prefixes.flatMap { prefix in
            commonSuffixes.map { "\(prefix)\($0)" }
        }
        return numeric + common
    }
}
