import Foundation

/// Rated battery capacity by model identifier (from regulatory filings), used to
/// turn % per minute into watts. Unknown models fall back to a typical size and
/// the user can set the real value.
enum DeviceBattery {
    static let nominalVolts = 3.85
    /// Typical sizes when the model is unknown (iPads are much bigger than iPhones).
    @MainActor static var fallbackMah: Int { Device.isPad ? 8000 : 3500 }

    static let capacityMah: [String: Int] = [
        "iPhone13,1": 2227, "iPhone13,2": 2815, "iPhone13,3": 2815, "iPhone13,4": 3687,
        "iPhone14,4": 2406, "iPhone14,5": 3227, "iPhone14,2": 3095, "iPhone14,3": 4352, "iPhone14,6": 2018,
        "iPhone14,7": 3279, "iPhone14,8": 4325, "iPhone15,2": 3200, "iPhone15,3": 4323,
        "iPhone15,4": 3349, "iPhone15,5": 4383, "iPhone16,1": 3274, "iPhone16,2": 4422,
        "iPhone17,3": 3561, "iPhone17,4": 4674, "iPhone17,1": 3582, "iPhone17,2": 4685, "iPhone17,5": 4005,
    ]

    static var modelIdentifier: String {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? "Simulator"
        #else
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        #endif
    }

    static var knownCapacityMah: Int? { capacityMah[modelIdentifier] }

    static func wattHours(mah: Int) -> Double { Double(mah) * nominalVolts / 1000 }
}
