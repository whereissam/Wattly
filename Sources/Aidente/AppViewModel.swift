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
    @Published var auditLogEntries: [String] = []
    @Published var smcKeyValues: [String: String] = [:]
    @Published var helperDiagnostics: [String: String] = [:]
    @Published var showHelperInstallSheet: Bool = false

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

        helperClient.connect()
        isConnected = helperClient.isConnected

        guard isConnected else {
            chargeControlEnabled = false
            return
        }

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
        chargeControlEnabled = true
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
        showHelperInstallSheet = true
    }

    func confirmInstallHelper() {
        do {
            let service = SMAppService.daemon(plistName: "com.aidente.helper.plist")
            try service.register()
            helperInstalled = true
        } catch {
            helperInstalled = false
        }
    }

    func uninstallHelper() {
        Task {
            try? await helperClient.prepareForUninstall()
            let service = SMAppService.daemon(plistName: "com.aidente.helper.plist")
            try? await service.unregister()
            await MainActor.run {
                helperInstalled = false
                helperClient.disconnect()
                isConnected = false
            }
        }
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

    // MARK: - Diagnostics

    func fetchAuditLog(count: Int = 100) {
        Task {
            do {
                let entries = try await helperClient.getAuditLog(count: count)
                await MainActor.run {
                    auditLogEntries = entries
                }
            } catch {
                await MainActor.run {
                    auditLogEntries = ["Error fetching audit log: \(error.localizedDescription)"]
                }
            }
        }
    }

    func fetchSMCKeyValues() {
        Task {
            do {
                let values = try await helperClient.readSMCKeyValues()
                await MainActor.run {
                    smcKeyValues = values
                }
            } catch {
                await MainActor.run {
                    smcKeyValues = ["error": error.localizedDescription]
                }
            }
        }
    }

    func fetchHelperDiagnostics() {
        Task {
            do {
                let info = try await helperClient.getHelperDiagnostics()
                await MainActor.run {
                    helperDiagnostics = info
                }
            } catch {
                await MainActor.run {
                    helperDiagnostics = ["error": error.localizedDescription]
                }
            }
        }
    }

    // MARK: - Reset

    func resetChargingToDefault() {
        Task {
            try? await helperClient.resetToDefault()
            await MainActor.run {
                refreshBattery()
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
