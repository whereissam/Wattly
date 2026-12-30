import SwiftUI
import UIKit

/// Live state of this iPhone's battery, from the little iOS exposes.
@MainActor
final class PhoneBatteryModel: ObservableObject {
    @Published private(set) var level: Int?
    @Published private(set) var state: UIDevice.BatteryState = .unknown
    @Published private(set) var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published private(set) var thermal = ProcessInfo.processInfo.thermalState
    /// Saved after every reading: iOS suspends the app in the background, and the
    /// charge should still be measured when it comes back or is relaunched.
    @Published private(set) var estimator = PhoneBatteryModel.loadEstimator() {
        didSet { if estimator != oldValue { Self.saveEstimator(estimator) } }
    }
    /// Where this charge was first seen (kept across relaunches).
    var sessionStart: ChargeRateEstimator.Step? { isPlugged ? estimator.start : nil }
    @Published var now = Date()

    @AppStorage("batteryCapacityMah") var customCapacityMah: Int = 0

    var capacityMah: Int { customCapacityMah > 0 ? customCapacityMah : (DeviceBattery.knownCapacityMah ?? DeviceBattery.fallbackMah) }
    var capacityIsGuess: Bool { customCapacityMah == 0 && DeviceBattery.knownCapacityMah == nil }
    var isCharging: Bool { state == .charging }
    var isPlugged: Bool { state == .charging || state == .full }
    var estimatedWatts: Double? { estimator.watts(capacityWh: DeviceBattery.wattHours(mah: capacityMah)) }
    var rate: ChargeRateEstimator.Rate? { estimator.rate() }

    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?

    func start() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let nc = NotificationCenter.default
        for name in [UIDevice.batteryLevelDidChangeNotification, UIDevice.batteryStateDidChangeNotification,
                     Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification,
                     UIApplication.willEnterForegroundNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.read() }
            })
        }
        // Level notifications can lag; polling keeps the estimate fresh.
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.read() }
        }
        read()
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        timer?.invalidate()
        timer = nil
    }

    private func read() {
        let device = UIDevice.current
        let t = Date()
        now = t
        state = device.batteryState
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        thermal = ProcessInfo.processInfo.thermalState
        guard device.batteryLevel >= 0 else { level = nil; return }
        let pct = Int((device.batteryLevel * 100).rounded())
        level = pct
        // .full keeps the session (the card shows it), anything unplugged starts over.
        if state == .full { return }
        estimator.record(level: pct, at: t, charging: state == .charging)
    }

    private static let storeKey = "chargeEstimator.v2"

    private static func loadEstimator() -> ChargeRateEstimator {
        guard let data = UserDefaults.standard.data(forKey: storeKey),
              let e = try? JSONDecoder().decode(ChargeRateEstimator.self, from: data) else { return ChargeRateEstimator() }
        return e
    }

    private static func saveEstimator(_ e: ChargeRateEstimator) {
        UserDefaults.standard.set(try? JSONEncoder().encode(e), forKey: storeKey)
    }
}
