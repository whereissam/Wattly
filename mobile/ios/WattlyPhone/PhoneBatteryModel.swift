import SwiftUI
import UIKit

/// Live state of this iPhone's battery, from the little iOS exposes.
@MainActor
final class PhoneBatteryModel: ObservableObject {
    @Published private(set) var level: Int?
    @Published private(set) var state: UIDevice.BatteryState = .unknown
    @Published private(set) var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published private(set) var thermal = ProcessInfo.processInfo.thermalState
    @Published private(set) var estimator = ChargeRateEstimator()
    @Published private(set) var sessionStart: (time: Date, level: Int)?
    @Published var now = Date()

    @AppStorage("batteryCapacityMah") var customCapacityMah: Int = 0

    var capacityMah: Int { customCapacityMah > 0 ? customCapacityMah : (DeviceBattery.knownCapacityMah ?? DeviceBattery.fallbackMah) }
    var capacityIsGuess: Bool { customCapacityMah == 0 && DeviceBattery.knownCapacityMah == nil }
    var isCharging: Bool { state == .charging }
    var isPlugged: Bool { state == .charging || state == .full }
    var estimatedWatts: Double? { estimator.watts(capacityWh: DeviceBattery.wattHours(mah: capacityMah), now: now) }

    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?

    func start() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let nc = NotificationCenter.default
        for name in [UIDevice.batteryLevelDidChangeNotification, UIDevice.batteryStateDidChangeNotification,
                     Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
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
        estimator.record(level: pct, at: t, charging: state == .charging)
        if isPlugged {
            if sessionStart == nil { sessionStart = (t, pct) }
        } else {
            sessionStart = nil
        }
    }
}
