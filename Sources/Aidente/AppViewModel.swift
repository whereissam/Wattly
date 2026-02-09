import SwiftUI
import AidenteKit
import BatteryKit
import ServiceManagement

/// Main view model driving the entire UI.
/// Observes battery state, charge control state, and helper connection.
@MainActor
final class AppViewModel: ObservableObject {

    // MARK: - Published State

    @Published var batteryStatus: BatteryStatus?
    @Published var controlState: ChargeControlState?
    @Published var hardwareInfo: HardwareInfo?
    @Published var helperInstalled: Bool = false
    @Published var helperVersion: String = ""
    @Published var isConnected: Bool = false
    @Published var chargeControlEnabled: Bool = false

    // MARK: - User Settings

    @AppStorage("chargeLimitPercent") var chargeLimitPercent: Int = 80
    @AppStorage("hardFloor") var hardFloor: Int = 20
    @AppStorage("experimentalEnabled") var experimentalEnabled: Bool = false
    @AppStorage("autoResetOnQuit") var autoResetOnQuit: Bool = true

    // MARK: - Internal

    private let reader = BatteryReader()
    private let detector = HardwareDetector()
    private let monitor = PowerSourceMonitor()
    private let helperClient = HelperClient()
    private var controller: ChargeLimitController?

    init() {
        hardwareInfo = detector.detect()
        refreshBattery()
        startMonitoring()
    }

    // MARK: - Battery Reading

    func refreshBattery() {
        batteryStatus = try? reader.readStatus()
    }

    // MARK: - Power Monitoring

    private func startMonitoring() {
        monitor.start { [weak self] _, status in
            Task { @MainActor in
                self?.batteryStatus = status
            }
        }
    }

    // MARK: - Charge Control

    func startChargeControl() {
        guard experimentalEnabled else { return }

        chargeControlEnabled = true

        helperClient.connect()
        isConnected = helperClient.isConnected

        let ctrl = ChargeLimitController(helperClient: helperClient)
        ctrl.limitPercent = chargeLimitPercent
        ctrl.hardFloor = hardFloor
        ctrl.onStateChange = { [weak self] state in
            Task { @MainActor in
                self?.controlState = state
            }
        }
        ctrl.start()
        controller = ctrl
    }

    func stopChargeControl() {
        chargeControlEnabled = false
        controller?.stop()
        controller = nil
        controlState = nil
    }

    func updateChargeLimit(_ percent: Int) {
        chargeLimitPercent = percent
        controller?.limitPercent = percent
    }

    func updateHardFloor(_ floor: Int) {
        hardFloor = floor
        controller?.hardFloor = floor
    }

    // MARK: - Helper Management

    func installHelper() {
        do {
            let service = SMAppService.daemon(plistName: "com.aidente.helper.plist")
            try service.register()
            helperInstalled = true
        } catch {
            helperInstalled = false
        }
    }

    func uninstallHelper() {
        let service = SMAppService.daemon(plistName: "com.aidente.helper.plist")
        try? service.unregister()
        helperInstalled = false
    }

    func checkHelperStatus() {
        let service = SMAppService.daemon(plistName: "com.aidente.helper.plist")
        helperInstalled = (service.status == .enabled)

        if helperInstalled {
            helperClient.connect()
            isConnected = helperClient.isConnected

            Task {
                if let version = try? await helperClient.getVersion() {
                    await MainActor.run {
                        helperVersion = "v\(version.version) (\(version.build))"
                    }
                }
            }
        }
    }

    // MARK: - Quit

    func onQuit() {
        if autoResetOnQuit {
            controller?.stop()
            Task { try? await helperClient.resetToDefault() }
        }
    }
}
