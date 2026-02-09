import SwiftUI
import AidenteKit
import BatteryKit
import ServiceManagement

/// Main view model driving the entire UI.
/// Observes battery state, charge control state, and helper connection.
@MainActor
final class AppViewModel: ObservableObject {

    /// Shared instance for App Intents access.
    static var shared: AppViewModel!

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

    // Calibration
    @Published var calibrationState: CalibrationController.CalibrationState?
    @Published var isCalibrating: Bool = false

    // MARK: - User Settings

    @AppStorage("chargeLimitPercent") var chargeLimitPercent: Int = 80
    @AppStorage("hardFloor") var hardFloor: Int = 20
    @AppStorage("experimentalEnabled") var experimentalEnabled: Bool = false
    @AppStorage("autoResetOnQuit") var autoResetOnQuit: Bool = true

    // Sailing mode
    @AppStorage("sailingModeEnabled") var sailingModeEnabled: Bool = false
    @AppStorage("sailingSpread") var sailingSpread: Int = 5

    // Heat protection
    @AppStorage("heatProtectionEnabled") var heatProtectionEnabled: Bool = false
    @AppStorage("heatThresholdCelsius") var heatThresholdCelsius: Double = 35.0

    // Menu bar display
    @AppStorage("showPercentInMenuBar") var showPercentInMenuBar: Bool = false
    @AppStorage("showWattsInMenuBar") var showWattsInMenuBar: Bool = false
    @AppStorage("menuBarUpdateInterval") var menuBarUpdateInterval: Double = 30.0

    // Notifications
    @AppStorage("notificationsEnabled") var notificationsEnabled: Bool = true

    // MARK: - Computed

    /// Current power in watts (voltage × |amperage| / 1000).
    var currentWatts: Double? {
        guard let status = batteryStatus else { return nil }
        return status.voltage * abs(status.amperage) / 1000.0
    }

    /// Whether calibration can be started.
    var canStartCalibration: Bool {
        !isCalibrating && chargeControlEnabled && (batteryStatus?.isACConnected == true)
    }

    // MARK: - Internal

    private let reader = BatteryReader()
    private let detector = HardwareDetector()
    private let monitor = PowerSourceMonitor()
    private let helperClient = HelperClient()
    private var controller: ChargeLimitController?
    private var calibrationController: CalibrationController?

    init() {
        Self.shared = self
        hardwareInfo = detector.detect()
        refreshBattery()
        startMonitoring()
        NotificationManager.shared.requestAuthorization()
        resumeCalibrationIfNeeded()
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
        ctrl.sailingModeEnabled = sailingModeEnabled
        ctrl.sailingSpread = sailingSpread
        ctrl.heatProtectionEnabled = heatProtectionEnabled
        ctrl.heatThresholdCelsius = heatThresholdCelsius
        ctrl.onStateChange = { [weak self] state in
            Task { @MainActor in
                self?.controlState = state
            }
        }
        ctrl.onHeatProtectionChange = { [weak self] active in
            Task { @MainActor in
                guard let self else { return }
                if active, let temp = self.batteryStatus?.temperature {
                    NotificationManager.shared.postHeatProtectionTriggered(temperature: temp)
                } else if !active {
                    NotificationManager.shared.postHeatProtectionCleared()
                }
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

    // MARK: - Sailing Mode

    func updateSailingMode(_ enabled: Bool) {
        sailingModeEnabled = enabled
        controller?.sailingModeEnabled = enabled
    }

    func updateSailingSpread(_ spread: Int) {
        sailingSpread = spread
        controller?.sailingSpread = spread
    }

    // MARK: - Heat Protection

    func updateHeatProtection(_ enabled: Bool) {
        heatProtectionEnabled = enabled
        controller?.heatProtectionEnabled = enabled
    }

    func updateHeatThreshold(_ celsius: Double) {
        heatThresholdCelsius = celsius
        controller?.heatThresholdCelsius = celsius
    }

    // MARK: - Calibration

    func startCalibration() {
        guard canStartCalibration else { return }

        // Pause normal charge control
        controller?.stop()

        let cal = CalibrationController(helperClient: helperClient)
        cal.onStateChange = { [weak self] state in
            Task { @MainActor in
                self?.calibrationState = state
            }
        }
        cal.onPhaseChange = { [weak self] phase in
            NotificationManager.shared.postCalibrationPhaseChange(phase: phase)
            if phase == .complete {
                Task { @MainActor in
                    self?.finishCalibration()
                }
            }
        }
        cal.start()
        calibrationController = cal
        isCalibrating = true
    }

    func cancelCalibration() {
        calibrationController?.cancel()
        calibrationController = nil
        isCalibrating = false
        calibrationState = nil

        // Resume normal charge control if it was enabled
        if chargeControlEnabled {
            startChargeControl()
        }
    }

    private func finishCalibration() {
        calibrationController = nil
        isCalibrating = false
        NotificationManager.shared.postCalibrationComplete()

        // Resume normal charge control
        if chargeControlEnabled {
            startChargeControl()
        }
    }

    private func resumeCalibrationIfNeeded() {
        let cal = CalibrationController(helperClient: helperClient)
        guard cal.isActive else { return }

        cal.onStateChange = { [weak self] state in
            Task { @MainActor in
                self?.calibrationState = state
            }
        }
        cal.onPhaseChange = { [weak self] phase in
            NotificationManager.shared.postCalibrationPhaseChange(phase: phase)
            if phase == .complete {
                Task { @MainActor in
                    self?.finishCalibration()
                }
            }
        }
        cal.resumeIfNeeded()
        calibrationController = cal
        isCalibrating = true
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
        if isCalibrating {
            calibrationController?.cancel()
        }
        if autoResetOnQuit {
            controller?.stop()
            Task { try? await helperClient.resetToDefault() }
        }
    }
}
