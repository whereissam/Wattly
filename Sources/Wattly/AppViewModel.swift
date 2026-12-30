import SwiftUI
import os
import WattlyKit
import BatteryKit
import USBKit
import Security
import ServiceManagement
import WidgetKit

private let logger = Logger(subsystem: BundleIDs.app, category: "AppViewModel")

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
    @Published var helperInstallError: String?

    // Calibration
    @Published var calibrationState: CalibrationController.CalibrationState?
    @Published var isCalibrating: Bool = false
    @Published var calibrationPreconditions: CalibrationPrecondition?

    // Benchmark
    @Published var isBenchmarking: Bool = false
    @Published var benchmarkProgress: BenchmarkLiveSnapshot?
    @Published var benchmarkResults: [BenchmarkResult] = []
    /// Transient banner shown after a run finishes or fails to start.
    @Published var benchmarkMessage: String?

    // Charge override
    @Published var chargeOverride: ChargeOverride?

    // Global keyboard shortcuts (⌃⌥⌘B / L / T)
    @AppStorage("globalShortcutsEnabled") var globalShortcutsEnabled: Bool = true

    // Learned top-up
    @AppStorage("learnedTopUpEnabled") var learnedTopUpEnabled: Bool = false
    /// Day (yyyy-MM-dd of the expected unplug) of the last learned top-up, so it runs once a day.
    @AppStorage("lastLearnedTopUpDay") private var lastLearnedTopUpDay: String = ""
    @Published private(set) var unplugPattern = UnplugPattern.load()
    /// When the adapter was plugged in; nil while on battery.
    private var acConnectedAt: Date?
    private var learnedTopUpTask: Task<Void, Never>?
    /// The charge-resume time last sent to the helper.
    private var scheduledChargeResume: Date?

    // Schedule
    @Published var activeSchedule: ScheduleEntry?
    @Published var scheduleEntries: [ScheduleEntry] = []

    // Multi-session conflict
    @Published var sessionConflictInfo: [String: String]?

    // Managed policy (MDM)
    @Published var managedPolicy = ManagedPolicy.load()

    // Helper version mismatch
    @Published var helperVersionMismatch: Bool = false

    // Setup wizard
    @Published var showSetupWizard: Bool = false

    // Timeline
    @Published var recentTimelineEvents: [TimelineEvent] = []

    // Override detection
    @Published var detectedOverrideCauses: [OverrideCause] = []

    // Stress score
    @Published var todayStressScore: DailyStressScore?

    // USB-C connections
    @Published var connections: [USBPortStatus] = []

    // MARK: - Reason Engine

    private let reasonEngine = ReasonEngine()

    // MARK: - User Settings

    @AppStorage("chargeLimitPercent") var chargeLimitPercent: Int = 80
    @AppStorage("hardFloor") var hardFloor: Int = 20
    @AppStorage("experimentalEnabled") var experimentalEnabled: Bool = false
    @AppStorage("autoResetOnQuit") var autoResetOnQuit: Bool = true

    // Sailing mode
    @AppStorage("sailingModeEnabled") var sailingModeEnabled: Bool = true
    @AppStorage("sailingSpread") var sailingSpread: Int = 5

    // Heat protection
    @AppStorage("heatProtectionEnabled") var heatProtectionEnabled: Bool = true
    @AppStorage("heatThresholdCelsius") var heatThresholdCelsius: Double = 35.0

    // Discharge control
    @AppStorage("dischargeEnabled") var dischargeEnabled: Bool = false

    // Sleep & quit behavior
    @AppStorage("inhibitChargingOnSleep") var inhibitChargingOnSleep: Bool = true
    @AppStorage("persistOnQuit") var persistOnQuit: Bool = false
    @AppStorage("preventSleepUntilLimit") var preventSleepUntilLimit: Bool = false

    // MagSafe LED
    @AppStorage("magSafeLEDEnabled") var magSafeLEDEnabled: Bool = true

    // Power flow
    @AppStorage("showPowerFlow") var showPowerFlow: Bool = true

    // Menu bar display
    @AppStorage("showPercentInMenuBar") var showPercentInMenuBar: Bool = true
    @AppStorage("showWattsInMenuBar") var showWattsInMenuBar: Bool = true
    @AppStorage("showHardwarePercent") var showHardwarePercent: Bool = true
    @AppStorage("menuBarUpdateInterval") var menuBarUpdateInterval: Double = 30.0
    @AppStorage("menuBarIconStyle") var menuBarIconStyle: String = "Wattly"
    @AppStorage("menuBarItemSpacing") var menuBarItemSpacing: Double = 2.0
    @AppStorage("showMenuBarSparkline") var showMenuBarSparkline: Bool = false

    /// In-memory ring buffer of recent battery percentages for the menu bar
    /// sparkline. Ephemeral by design — fills as samples arrive, resets on relaunch.
    @Published private(set) var recentBatteryLevels: [Int] = []
    /// Last 24 h of level / temperature / power for the Overview charts.
    @Published private(set) var liveSamples: [LiveSample] = LiveHistory.shared.samples()
    private var liveSampleTask: Task<Void, Never>?
    /// Measured system draw (SMC `PSTR`), refreshed with the live samples.
    @Published private(set) var measuredSystemWatts: Double?
    /// Measured DC-in power (SMC `VD0R` × `ID0R`), shared with the iPhone app.
    private var measuredInputWatts: Double?
    private let powerReader: PowerReader? = (try? SMCClient()).map { PowerReader(backend: $0, pmsetThermProvider: { nil }) }

    /// Power flow for the current reading. During a forced discharge macOS
    /// reports the adapter as gone; we know better, so say it is plugged in.
    var powerFlow: PowerFlowData? {
        guard let status = batteryStatus else { return nil }
        return PowerFlowData.from(status, measuredSystemWatts: measuredSystemWatts,
                                  forcedDischarge: controlState?.isDischarging == true)
    }

    /// The charger is plugged in, even while Wattly is draining the battery.
    var isAdapterPluggedIn: Bool {
        batteryStatus?.isACConnected == true || controlState?.isDischarging == true
    }

    private func recordLiveSample() {
        guard let status = batteryStatus, let flow = powerFlow else { return }
        if LiveHistory.shared.record(status: status, watts: flow.systemWattsKnown ? flow.systemWatts : nil) {
            liveSamples = LiveHistory.shared.samples()
        }
    }

    /// Refresh every 10 s so the power flow is live; the history keeps one
    /// sample a minute (LiveHistory throttles itself).
    private func startLiveSampling() {
        liveSampleTask?.cancel()
        let reader = powerReader
        liveSampleTask = Task { [weak self] in
            while !Task.isCancelled {
                let snap = await Task.detached(priority: .utility) {
                    reader?.snapshot()
                }.value
                await MainActor.run {
                    self?.measuredSystemWatts = snap?.systemPowerWatts.flatMap { $0 > 0 ? $0 : nil }
                    self?.measuredInputWatts = snap?.inputPowerWatts
                    self?.refreshBattery()
                    self?.recordLiveSample()
                }
                try? await Task.sleep(nanoseconds: 10_000_000_000)
            }
        }
    }
    private static let maxSparklineSamples = 40

    /// Append a battery level for the sparkline trend (drops the oldest past the cap).
    private func recordBatteryLevel(_ percent: Int) {
        guard (0...100).contains(percent) else { return }
        recentBatteryLevels.append(percent)
        if recentBatteryLevels.count > Self.maxSparklineSamples {
            recentBatteryLevels.removeFirst(recentBatteryLevels.count - Self.maxSparklineSamples)
        }
    }

    // Notifications
    @AppStorage("notificationsEnabled") var notificationsEnabled: Bool = true

    // Recommended mode (legacy — superseded by currentMode)
    @AppStorage("recommendedModeEnabled") var recommendedModeEnabled: Bool = true

    // Mode-based UX
    @AppStorage("currentMode") var currentModeRaw: String = WattlyMode.protect.rawValue

    // Smart alerts
    @AppStorage("smartAlertsEnabled") var smartAlertsEnabled: Bool = true

    // Periodic battery health report
    @AppStorage("healthReportEnabled") var healthReportEnabled: Bool = false
    @AppStorage("healthReportInterval") var healthReportInterval: String = HealthReport.Interval.weekly.rawValue

    // Onboarding
    @AppStorage("hasCompletedOnboarding") var hasCompletedOnboarding: Bool = false
    @AppStorage("onboardingVersion") var onboardingVersion: Int = 0
    @AppStorage("onboardingStep") var onboardingStep: Int = 0

    // UI text size (0=small, 1=default, 2=large, 3=extra large)
    @Published var uiTextSize: Int = UserDefaults.standard.object(forKey: "uiTextSize") as? Int ?? 1 {
        didSet { UserDefaults.standard.set(uiTextSize, forKey: "uiTextSize") }
    }

    // MARK: - Computed

    /// Resolved menu bar icon style from the persisted string.
    var resolvedIconStyle: MenuBarIconStyle {
        MenuBarIconStyle(stored: menuBarIconStyle)
    }

    /// Font scale factor derived from `uiTextSize` for the custom scaled-font system.
    var fontScale: CGFloat {
        switch uiTextSize {
        case 0: return 0.85
        case 2: return 1.35
        case 3: return 1.5
        default: return 1.0
        }
    }

    /// Current power in watts (voltage × |amperage| / 1000).
    /// Falls back to adapter wattage when battery amperage is ~0 (idle on AC).
    var currentWatts: Double? {
        guard let status = batteryStatus else { return nil }
        let batteryPower = status.voltage * abs(status.amperage) / 1000.0
        if batteryPower < 0.1 && status.isACConnected, let adapterW = status.adapterWatts {
            return adapterW
        }
        return batteryPower
    }

    /// Last calibration completion date, if any.
    var lastCalibrationDate: Date? {
        let ts = UserDefaults.standard.double(forKey: "lastCalibrationDate")
        guard ts > 0 else { return nil }
        return Date(timeIntervalSince1970: ts)
    }

    /// Human-readable battery age from manufacture date.
    var batteryAge: String? {
        guard let mfg = batteryStatus?.manufactureDate else { return nil }
        let components = Calendar.current.dateComponents([.year, .month], from: mfg, to: Date())
        let years = components.year ?? 0
        let months = components.month ?? 0
        if years > 0 {
            return months > 0 ? "\(years)y \(months)m" : "\(years)y"
        }
        return "\(months)m"
    }

    /// Whether calibration can be started.
    var canStartCalibration: Bool {
        !isCalibrating && chargeControlEnabled && (batteryStatus?.isACConnected == true)
    }

    /// Whether this hardware supports force discharge (CH0I key available).
    var supportsDischarge: Bool {
        hardwareInfo?.smcKeys.forceDischargeKey != nil
    }

    /// Whether this hardware supports MagSafe LED control (ACLC key available).
    var supportsMagSafeLED: Bool {
        hardwareInfo?.smcKeys.magSafeLEDKey != nil
    }

    /// Whether discharge can be started right now.
    var canStartDischarge: Bool {
        supportsDischarge && chargeControlEnabled
            && (batteryStatus?.isACConnected == true)
            && (batteryStatus?.currentPercent ?? 0) > chargeLimitPercent
            && controlState?.isDischarging != true
    }

    /// Whether another session is actively controlling charging.
    var hasSessionConflict: Bool {
        guard let info = sessionConflictInfo,
              let pidStr = info["activePID"],
              let activePID = Int(pidStr) else { return false }
        return activePID != ProcessInfo.processInfo.processIdentifier
    }

    /// Whether calibration is disabled by managed policy.
    var isCalibrationDisabledByPolicy: Bool { managedPolicy.disableCalibration }

    /// Whether discharge is disabled by managed policy.
    var isDischargeDisabledByPolicy: Bool { managedPolicy.disableDischarge }

    // MARK: - Internal

    private let reader = BatteryReader()
    private let detector = HardwareDetector()
    private let monitor = PowerSourceMonitor()
    private let helperClient = HelperClient()
    /// Shared helper connection, exposed so the fan controls reuse it instead of
    /// opening a second XPC connection + heartbeat.
    var sharedHelperClient: HelperClient { helperClient }
    private var controller: ChargeLimitController?
    private var calibrationController: CalibrationController?
    private var benchmarkController: BenchmarkController?
    private var topUpRevertTask: Task<Void, Never>?
    private var scheduleController: ScheduleController?
    private var lastWidgetReload: Date = .distantPast

    init() {
        Self.shared = self
        logger.info("AppViewModel.init — starting")
        hardwareInfo = detector.detect()
        managedPolicy = ManagedPolicy.load()
        refreshBattery()
        logger.info("AppViewModel.init — batteryStatus=\(self.batteryStatus != nil ? "loaded" : "nil", privacy: .public)")
        startMonitoring()
        startLiveSampling()
        AlertsController.shared.start()
        if !hasCompletedOnboarding || onboardingVersion < currentOnboardingVersion {
            showSetupWizard = true
        } else {
            NotificationManager.shared.requestAuthorization()
        }
        resumeCalibrationIfNeeded()
        loadPersistedOverride()
        loadSchedules()

        // Load timeline
        recentTimelineEvents = TimelineStore.shared.recentEvents(count: 10)

        // Auto-start charge control if experimental was previously enabled
        if experimentalEnabled {
            startChargeControl()
        }

        startScheduleController()
        startLearnedTopUp()
        WidgetCommand.observe { command in
            Task { @MainActor in AppViewModel.shared?.handleWidgetCommand(command) }
        }

        // Evaluate first-week drip tips
        DripTips.shared.evaluate(chargeLimitPercent: chargeLimitPercent)

        // Evaluate periodic health report (fires only when the interval has elapsed)
        HealthReport.shared.evaluate()

        // Launch-time overcharge check (once per session, after override/schedule loaded).
        if smartAlertsEnabled, let status = batteryStatus {
            let scheduleTargetsFull = scheduleEntries.contains { $0.enabled && $0.targetPercent >= 100 }
            SmartAlerts.shared.checkLaunchOvercharge(
                status: status,
                chargeLimitPercent: chargeLimitPercent,
                chargeOverrideActive: chargeOverride != nil,
                scheduleTargetsFull: scheduleTargetsFull
            )
        }
    }

    /// Called when the user toggles experimental mode on/off.
    func setExperimentalEnabled(_ enabled: Bool) {
        experimentalEnabled = enabled
        if enabled {
            startChargeControl()
        } else {
            stopChargeControl()
        }
    }

    // MARK: - Battery Reading

    func refreshBattery() {
        batteryStatus = try? reader.readStatus()
        if let percent = batteryStatus?.currentPercent { recordBatteryLevel(percent) }
        logger.debug("refreshBattery — percent=\(self.batteryStatus?.currentPercent ?? -1), isCharging=\(self.batteryStatus?.isCharging ?? false)")
    }

    // MARK: - USB-C Connections

    /// Scan USB-C ports for cable/charger/device capability off the main
    /// thread (IOKit + system_profiler are blocking), then publish the
    /// snapshot back on the main actor.
    func refreshConnections() {
        let watts = batteryStatus?.adapterWatts.map { Int($0.rounded()) }
        let phoneReader = PhoneLink.shared.isEnabled ? PhoneLink.shared.phoneReader : nil
        Task {
            let (snapshot, phones) = await Task.detached(priority: .utility) {
                (USBConnectionScanner(adapterWatts: watts).scan(), phoneReader?.read() ?? [])
            }.value
            self.connections = snapshot
            PhoneLink.shared.update(battery: self.batteryStatus, inputWatts: self.measuredInputWatts,
                                    systemWatts: self.measuredSystemWatts, ports: snapshot, phones: phones)
        }
    }

    // MARK: - Power Monitoring

    private func startMonitoring() {
        monitor.start { [weak self] event, status in
            Task { @MainActor in
                guard let self else { return }
                self.batteryStatus = status
                self.recordBatteryLevel(status.currentPercent)
                logger.debug("PowerSourceMonitor — event=\(String(describing: event), privacy: .public), percent=\(status.currentPercent)")
                self.checkChargeOverrideExpiry()
                self.recordUnplug(event)
                self.handleTopUpACEvent(event)
                // Re-arm the "charged and holding" notification for the next charge session.
                if case .acDisconnected = event { self.chargeCompletionNotified = false }
                BatteryHistory.shared.recordSample(from: status)
                StressScoreEngine.shared.recordSample(status: status)
                // Only record real measurements; an unmeasured AC draw is not 0 W.
                let flow = PowerFlowData.from(status)
                if flow.systemWattsKnown {
                    PowerHistory.shared.recordSample(systemWatts: flow.systemWatts)
                }
                ChargeSessionLog.shared.recordSample(status: status)
                self.recordLiveSample()
                HealthReport.shared.evaluate()
                self.todayStressScore = StressScoreEngine.shared.todayScore()
                self.writeWidgetState()
                // Throttle widget reloads to at most once per 60 seconds
                if Date().timeIntervalSince(self.lastWidgetReload) >= 60 {
                    self.lastWidgetReload = Date()
                    WidgetCenter.shared.reloadAllTimelines()
                }
                if self.smartAlertsEnabled {
                    SmartAlerts.shared.evaluate(status: status)
                    SmartAlerts.shared.evaluateChargingStall(
                        status: status,
                        controlState: self.controlState,
                        chargeLimitPercent: self.chargeLimitPercent,
                        chargeOverrideActive: self.chargeOverride != nil
                    )
                }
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

        let hw = hardwareInfo ?? detector.detect()
        let ctrl = ChargeLimitController(helperClient: helperClient, hardwareInfo: hw)
        ctrl.limitPercent = chargeLimitPercent
        ctrl.hardFloor = hardFloor
        ctrl.sailingModeEnabled = sailingModeEnabled
        ctrl.sailingSpread = sailingSpread
        ctrl.heatProtectionEnabled = heatProtectionEnabled
        ctrl.heatThresholdCelsius = heatThresholdCelsius
        ctrl.dischargeEnabled = dischargeEnabled
        ctrl.inhibitChargingOnSleep = inhibitChargingOnSleep
        ctrl.preventSleepUntilLimit = preventSleepUntilLimit
        ctrl.magSafeLEDEnabled = magSafeLEDEnabled
        ctrl.onStateChange = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                logger.debug("controlState updated — isActive=\(state.isActive), isDischarging=\(state.isDischarging)")
                self.syncSystemChargeLimit(limit: state.limitPercent)

                // Populate reasons via ReasonEngine
                var enrichedState = state
                enrichedState.reasons = self.reasonEngine.reasons(
                    controlState: state,
                    batteryPercent: self.batteryStatus?.currentPercent,
                    temperature: self.batteryStatus?.temperature,
                    isCharging: self.batteryStatus?.isCharging,
                    hasOverride: self.chargeOverride != nil,
                    overrideDescription: self.chargeOverride?.mode == .untilUnplug ? "reverts on unplug" : nil,
                    activeScheduleName: self.activeSchedule?.name,
                    isCalibrating: self.isCalibrating,
                    calibrationDescription: self.calibrationState?.phaseDescription,
                    helperInstalled: self.helperInstalled,
                    chargeControlEnabled: self.chargeControlEnabled
                )

                // Record timeline events on state transitions
                self.recordTimelineTransitions(previous: self.controlState, current: enrichedState)
                self.notifyChargeCompletionIfNeeded(previous: self.controlState, current: enrichedState)

                self.controlState = enrichedState
                self.recentTimelineEvents = TimelineStore.shared.recentEvents(count: 10)
                self.writeWidgetState()
                WidgetCenter.shared.reloadAllTimelines()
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
        ctrl.onDegradedTooLong = { [weak self] in
            NotificationManager.shared.postControlDegraded()
            Task { @MainActor in
                guard let self else { return }
                self.recentTimelineEvents = TimelineStore.shared.recentEvents(count: 10)
            }
        }
        ctrl.start()
        controller = ctrl
        chargeControlEnabled = true
        TimelineStore.shared.record(kind: .controlStarted,
            title: "Charge control started",
            subtitle: "Limit set to \(chargeLimitPercent)%")
        recentTimelineEvents = TimelineStore.shared.recentEvents(count: 10)
    }

    func stopChargeControl() {
        chargeControlEnabled = false
        syncSystemChargeLimit(limit: nil)
        controller?.stop()
        controller = nil
        controlState = nil
        TimelineStore.shared.record(kind: .controlStopped, title: "Charge control stopped")
        recentTimelineEvents = TimelineStore.shared.recentEvents(count: 10)
        writeWidgetState()
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - Timeline Recording

    private func recordTimelineTransitions(previous: ChargeControlState?, current: ChargeControlState) {
        let wasInhibiting = previous?.isInhibiting ?? false
        let wasDischarging = previous?.isDischarging ?? false
        let wasHeatActive = previous?.isHeatProtectionActive ?? false
        let wasDegraded = previous?.confidence == .degraded

        // Charging paused
        if current.isInhibiting && !wasInhibiting && !current.isDischarging {
            let reason = current.reasons.first?.localizedDescription
            if current.isHeatProtectionActive && !wasHeatActive {
                TimelineStore.shared.record(kind: .heatProtectionTriggered,
                    title: "Heat protection triggered",
                    subtitle: reason)
            } else {
                TimelineStore.shared.record(kind: .chargingPaused,
                    title: "Charging paused at \(current.limitPercent)%",
                    subtitle: reason)
            }
        }

        // Charging resumed
        if !current.isInhibiting && wasInhibiting {
            TimelineStore.shared.record(kind: .chargingResumed,
                title: "Charging resumed",
                subtitle: current.reasons.first?.localizedDescription)
        }

        // Discharge started/stopped
        if current.isDischarging && !wasDischarging {
            TimelineStore.shared.record(kind: .dischargingStarted,
                title: String(localized: "Discharging to \(current.limitPercent)%"))
        }
        if !current.isDischarging && wasDischarging {
            TimelineStore.shared.record(kind: .dischargingStopped,
                title: "Discharge stopped")
        }

        // Heat protection cleared
        if !current.isHeatProtectionActive && wasHeatActive {
            TimelineStore.shared.record(kind: .heatProtectionCleared,
                title: "Heat protection cleared")
        }

        // macOS override detected/cleared
        if current.confidence == .degraded && !wasDegraded {
            let causes = OverrideDetector.shared.detect()
            detectedOverrideCauses = causes
            OverrideDetector.shared.startEpisode(causes: causes)
            let causeText = causes.map(\.title).joined(separator: ", ")
            TimelineStore.shared.record(kind: .macOSOverrideDetected,
                title: "macOS override detected",
                subtitle: causeText)
        }
        if current.confidence == .full && wasDegraded {
            if let episode = OverrideDetector.shared.endEpisode() {
                let causeText = episode.detectedCauses.joined(separator: ", ")
                TimelineStore.shared.record(kind: .macOSOverrideCleared,
                    title: "Override cleared (\(episode.durationDescription))",
                    subtitle: causeText)
            } else {
                TimelineStore.shared.record(kind: .macOSOverrideCleared,
                    title: "macOS override cleared",
                    subtitle: "Full control restored")
            }
            detectedOverrideCauses = []
        }
    }

    // MARK: - Charge Completion Notification

    /// Whether the "charged and holding" notification has already fired for the
    /// current charge session. Reset on AC disconnect so the next plug-in can notify.
    private var chargeCompletionNotified = false

    /// A state where the battery has reached the limit and is holding there —
    /// not actively discharging toward it and not paused for heat.
    private func isHoldingAtLimit(_ state: ChargeControlState?) -> Bool {
        guard let state else { return false }
        return state.isInhibiting && !state.isDischarging && !state.isHeatProtectionActive
    }

    /// Fire a one-shot "charged to X% and holding" notification the first time
    /// the battery settles at the limit during a charge session. Sailing-mode
    /// float cycles and heat-protection blips don't re-fire — only AC disconnect
    /// re-arms it (see `startMonitoring`).
    private func notifyChargeCompletionIfNeeded(previous: ChargeControlState?, current: ChargeControlState) {
        let nowHolding = isHoldingAtLimit(current)

        // First observed state: if already holding at launch, treat as already
        // notified so we don't fire a notification for a state we didn't transition into.
        guard previous != nil else {
            chargeCompletionNotified = nowHolding
            return
        }

        guard nowHolding, !isHoldingAtLimit(previous), !chargeCompletionNotified else { return }

        chargeCompletionNotified = true
        let reason = current.reasons.first?.localizedDescription
        NotificationManager.shared.postChargeCompletion(limitPercent: current.limitPercent, reason: reason)
    }

    func updateChargeLimit(_ percent: Int) {
        let clamped = managedPolicy.clampPercent(percent)
        chargeLimitPercent = clamped
        controller?.limitPercent = clamped
        detectModeFromSettings()
        writeWidgetState()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func updateHardFloor(_ floor: Int) {
        hardFloor = floor
        controller?.hardFloor = floor
    }

    // MARK: - Sailing Mode

    func updateSailingMode(_ enabled: Bool) {
        sailingModeEnabled = enabled
        controller?.sailingModeEnabled = enabled
        detectModeFromSettings()
    }

    func updateSailingSpread(_ spread: Int) {
        sailingSpread = spread
        controller?.sailingSpread = spread
        detectModeFromSettings()
    }

    // MARK: - Heat Protection

    func updateHeatProtection(_ enabled: Bool) {
        heatProtectionEnabled = enabled
        controller?.heatProtectionEnabled = enabled
        detectModeFromSettings()
    }

    func updateHeatThreshold(_ celsius: Double) {
        heatThresholdCelsius = celsius
        controller?.heatThresholdCelsius = celsius
        detectModeFromSettings()
    }

    // MARK: - Discharge Control

    func updateDischargeEnabled(_ enabled: Bool) {
        dischargeEnabled = enabled
        controller?.dischargeEnabled = enabled
        detectModeFromSettings()
    }

    // MARK: - Sleep & Quit

    func updateInhibitChargingOnSleep(_ enabled: Bool) {
        inhibitChargingOnSleep = enabled
        controller?.inhibitChargingOnSleep = enabled
    }

    func updatePreventSleepUntilLimit(_ enabled: Bool) {
        preventSleepUntilLimit = enabled
        controller?.preventSleepUntilLimit = enabled
    }

    // MARK: - MagSafe LED

    func updateMagSafeLED(_ enabled: Bool) {
        magSafeLEDEnabled = enabled
        controller?.magSafeLEDEnabled = enabled
        controller?.evaluateNow()
    }

    // MARK: - Recommended Mode (legacy — use setMode instead)

    func enableRecommendedMode() {
        setMode(.protect)
    }

    func disableRecommendedMode() {
        recommendedModeEnabled = false
    }

    // MARK: - Mode-Based UX

    /// Current mode (computed from persisted raw value).
    var currentMode: WattlyMode {
        WattlyMode(rawValue: currentModeRaw) ?? .protect
    }

    /// Whether mode detection should be suppressed (during setMode atomic apply).
    private var _suppressModeDetection = false

    /// Switch to a new mode, applying all underlying settings atomically.
    func setMode(_ mode: WattlyMode) {
        guard mode != .custom else { return } // Custom is auto-detected only

        let settings = ModeSettings.settings(for: mode)

        // Save the user's original limit BEFORE changing anything (for top-up revert)
        let originalLimit = chargeLimitPercent

        // Cancel any existing override FIRST, restoring to current limit
        // (before we change the limit to the new mode's value)
        if chargeOverride != nil {
            // Bypass cancelChargeOverride() to avoid restoring the override's
            // previousLimit — we're about to set a new limit anyway
            topUpRevertTask?.cancel()
            topUpRevertTask = nil
            ChargeOverride.clear()
            chargeOverride = nil
        }

        // Suppress mode detection during atomic apply
        _suppressModeDetection = true

        // Apply all settings atomically
        updateChargeLimit(settings.chargeLimit)
        updateSailingMode(settings.sailingEnabled)
        updateSailingSpread(settings.sailingSpread)
        updateHeatProtection(settings.heatProtectionEnabled)
        updateHeatThreshold(settings.heatThresholdCelsius)
        updateDischargeEnabled(settings.dischargeEnabled)
        updateHardFloor(RecommendedModeDefaults.hardFloor)
        notificationsEnabled = true

        _suppressModeDetection = false

        // Ensure charge control is on
        if settings.experimentalEnabled && !experimentalEnabled {
            experimentalEnabled = true
        }
        if !chargeControlEnabled && settings.experimentalEnabled {
            startChargeControl()
        }

        // Travel mode uses top-up — capture the ORIGINAL limit for revert
        if settings.usesTopUp {
            topUpRevertTask?.cancel()
            topUpRevertTask = nil
            let override = ChargeOverride(untilUnplug: originalLimit)
            override.save()
            chargeOverride = override
            // chargeLimit is already 100 from settings.chargeLimit
            TimelineStore.shared.record(kind: .topUpStarted,
                title: "Top-up started (Travel mode)",
                subtitle: "Charging to 100% \u{2014} reverts to \(originalLimit)% on unplug")
            recentTimelineEvents = TimelineStore.shared.recentEvents(count: 10)
        }

        // Update legacy flag
        recommendedModeEnabled = (mode == .protect)

        // Persist mode
        currentModeRaw = mode.rawValue

        // Record timeline
        TimelineStore.shared.record(kind: .controlStarted,
            title: "Switched to \(mode.displayName) mode",
            subtitle: mode.subtitle)
        recentTimelineEvents = TimelineStore.shared.recentEvents(count: 10)
    }

    /// Check if current settings still match the persisted mode.
    /// If not, auto-switch to Custom.
    func detectModeFromSettings() {
        guard !_suppressModeDetection else { return }

        let mode = currentMode
        guard mode != .custom else { return }

        let expected = ModeSettings.settings(for: mode)
        let mismatched =
            chargeLimitPercent != expected.chargeLimit ||
            sailingModeEnabled != expected.sailingEnabled ||
            sailingSpread != expected.sailingSpread ||
            heatProtectionEnabled != expected.heatProtectionEnabled ||
            heatThresholdCelsius != expected.heatThresholdCelsius ||
            dischargeEnabled != expected.dischargeEnabled

        if mismatched {
            currentModeRaw = WattlyMode.custom.rawValue
        }
    }

    // MARK: - Override Detection

    /// Re-run override detection (for "Check Again" button).
    func runOverrideDetection() {
        detectedOverrideCauses = OverrideDetector.shared.detect()
    }

    // MARK: - Quick Actions (Use-Case Shortcuts)

    /// Whether "Charge to full by tomorrow morning" is relevant.
    var canChargeByMorning: Bool {
        chargeControlEnabled
            && (batteryStatus?.currentPercent ?? 100) < 100
            && chargeOverride == nil
            && !scheduleEntries.contains(where: { $0.name == "Charge by morning" && $0.enabled })
    }

    /// Whether "Pause charging tonight" is relevant.
    var canPauseTonight: Bool {
        chargeControlEnabled
            && batteryStatus?.isACConnected == true
            && chargeOverride == nil
    }

    /// Whether "Charge to full now" is relevant.
    var canChargeToFullNow: Bool {
        chargeControlEnabled
            && chargeLimitPercent < 100
            && (batteryStatus?.currentPercent ?? 100) < 100
            && batteryStatus?.isACConnected == true
            && chargeOverride == nil
    }

    /// One-tap: charge to 100% by tomorrow 8 AM using ready-by schedule.
    func chargeByTomorrowMorning() {
        let entry = ScheduleEntry(
            name: "Charge by morning",
            mode: .readyBy,
            days: Set(Weekday.allCases),
            endTime: DateComponents(hour: 8, minute: 0),
            targetPercent: 100,
            outsidePercent: chargeLimitPercent,
            isOneTime: true
        )
        saveScheduleEntry(entry)
        TimelineStore.shared.record(kind: .scheduleActivated,
            title: "Quick action: Charge by morning",
            subtitle: "Ready by 8:00 AM tomorrow")
        recentTimelineEvents = TimelineStore.shared.recentEvents(count: 10)
    }

    /// One-tap: pause charging until the next 6 AM.
    func pauseChargingTonight() {
        let calendar = Calendar.current
        let now = Date()

        // Find the next 6 AM that is at least 1 hour away
        var target = calendar.startOfDay(for: now)
        target = calendar.date(bySettingHour: 6, minute: 0, second: 0, of: target)!
        // If target is in the past or less than 1h away, use tomorrow's 6 AM
        if target.timeIntervalSince(now) < 3600 {
            target = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
            target = calendar.date(bySettingHour: 6, minute: 0, second: 0, of: target)!
        }

        let currentLimit = chargeLimitPercent
        let currentPercent = batteryStatus?.currentPercent ?? currentLimit
        let override = ChargeOverride(
            expiresAt: target,
            previousLimit: currentLimit
        )
        override.save()
        chargeOverride = override
        // Set limit to current battery percent to effectively pause charging
        controller?.limitPercent = max(currentPercent, hardFloor)

        TimelineStore.shared.record(kind: .topUpStarted,
            title: "Quick action: Pause tonight",
            subtitle: "Charging paused until 6:00 AM")
        recentTimelineEvents = TimelineStore.shared.recentEvents(count: 10)
    }

    /// One-tap: charge to 100% now, revert on unplug.
    func chargeToFullNow() {
        startTopUp()
    }

    // MARK: - Charge Override

    func startChargeOverride(hours: Int) {
        let override = ChargeOverride(
            expiresAt: Date().addingTimeInterval(TimeInterval(hours * 3600)),
            previousLimit: chargeLimitPercent
        )
        override.save()
        chargeOverride = override
        updateChargeLimit(100)
    }

    func startTopUp() {
        topUpRevertTask?.cancel()
        topUpRevertTask = nil
        let override = ChargeOverride(untilUnplug: chargeLimitPercent)
        override.save()
        chargeOverride = override
        updateChargeLimit(100)
        TimelineStore.shared.record(kind: .topUpStarted,
            title: "Top-up started",
            subtitle: "Charging to 100% \u{2014} reverts on unplug")
        recentTimelineEvents = TimelineStore.shared.recentEvents(count: 10)
    }

    func cancelChargeOverride() {
        topUpRevertTask?.cancel()
        topUpRevertTask = nil
        guard let override = chargeOverride else { return }
        updateChargeLimit(override.previousLimit)
        ChargeOverride.clear()
        chargeOverride = nil
        TimelineStore.shared.record(kind: .topUpReverted,
            title: "Top-up cancelled",
            subtitle: "Limit restored to \(override.previousLimit)%")
        recentTimelineEvents = TimelineStore.shared.recentEvents(count: 10)
    }

    private func checkChargeOverrideExpiry() {
        guard let override = chargeOverride else { return }
        if override.isExpired {
            updateChargeLimit(override.previousLimit)
            ChargeOverride.clear()
            chargeOverride = nil
        }
    }

    /// Handle AC connect/disconnect for "until unplug" top-up overrides.
    /// Uses a 5-second delay to handle brief AC fluctuations.
    private func handleTopUpACEvent(_ event: PowerEvent) {
        guard let override = chargeOverride, override.endsOnUnplug else {
            topUpRevertTask?.cancel()
            topUpRevertTask = nil
            return
        }

        switch event {
        case .acDisconnected:
            // Start 5s delay before reverting
            topUpRevertTask?.cancel()
            topUpRevertTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled else { return }
                guard let current = self.chargeOverride, current.endsOnUnplug else { return }
                self.updateChargeLimit(current.previousLimit)
                ChargeOverride.clear()
                self.chargeOverride = nil
                TimelineStore.shared.record(kind: .topUpReverted,
                    title: "Top-up auto-reverted",
                    subtitle: "AC disconnected \u{2014} limit restored to \(current.previousLimit)%")
                self.recentTimelineEvents = TimelineStore.shared.recentEvents(count: 10)
            }
        case .acConnected:
            // AC reconnected within the delay — cancel the revert
            topUpRevertTask?.cancel()
            topUpRevertTask = nil
        default:
            break
        }
    }

    // MARK: - Learned Top-Up

    private func startLearnedTopUp() {
        if batteryStatus?.isACConnected == true { acConnectedAt = Date() }
        learnedTopUpTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.evaluateLearnedTopUp()
                try? await Task.sleep(for: .seconds(120))
            }
        }
        // Re-plan right before sleep (so the helper's wake is current) and on wake.
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in AppViewModel.shared?.evaluateLearnedTopUp() }
            }
        }
    }

    /// Feed real unplugs to the pattern. A forced discharge makes macOS report
    /// the adapter as gone; that is not an unplug.
    private func recordUnplug(_ event: PowerEvent) {
        switch event {
        case .acConnected:
            if acConnectedAt == nil { acConnectedAt = Date() }
        case .acDisconnected:
            guard controlState?.isDischarging != true, !(dischargeEnabled && chargeControlEnabled) else { return }
            let now = Date()
            if let since = acConnectedAt,
               unplugPattern.record(unpluggedAt: now, pluggedFor: now.timeIntervalSince(since)) {
                unplugPattern.save()
            }
            acConnectedAt = nil
        default:
            break
        }
    }

    func setLearnedTopUpEnabled(_ enabled: Bool) {
        learnedTopUpEnabled = enabled
        if !enabled, chargeOverride?.isLearned == true { cancelChargeOverride() }
        evaluateLearnedTopUp()
    }

    /// The next expected morning unplug: today's while it is still ahead (or
    /// just past), otherwise tomorrow's. Nil while the pattern isn't clear.
    var nextLearnedUnplug: Date? {
        let now = Date()
        if let today = unplugPattern.predictedUnplug(on: now), today.addingTimeInterval(15 * 60) > now {
            return today
        }
        guard let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now) else { return nil }
        return unplugPattern.predictedUnplug(on: tomorrow)
    }

    /// Mornings recorded toward the next prediction (0…required).
    var learnedMorningsRecorded: Int {
        let target = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        return unplugPattern.morningsRecorded(for: target)
    }

    /// Start the learned top-up when it's time, then make sure the helper
    /// will wake the Mac and let it charge for the next planned charge
    /// (learned top-up or a schedule), in case the Mac is asleep then.
    func evaluateLearnedTopUp() {
        let learnedStart = learnedTopUpStep()
        guard chargeControlEnabled, isAdapterPluggedIn else {
            updateChargeResume(nil)
            return
        }
        let scheduleStart = scheduleController?.nextChargeStart()
        updateChargeResume([learnedStart, scheduleStart].compactMap { $0 }.min())
    }

    /// Starts the learned top-up if it's due; otherwise returns when it will start.
    private func learnedTopUpStep() -> Date? {
        let now = Date()
        guard learnedTopUpEnabled, chargeControlEnabled, chargeLimitPercent < 100,
              isAdapterPluggedIn, let percent = batteryStatus?.currentPercent,
              let unplug = nextLearnedUnplug else { return nil }
        let dayKey = Self.dayKeyFormatter.string(from: unplug)
        guard lastLearnedTopUpDay != dayKey, chargeOverride == nil else { return nil }
        if controlState?.isHeatProtectionActive != true,
           UnplugPattern.shouldStartTopUp(now: now, unplug: unplug, percent: percent) {
            lastLearnedTopUpDay = dayKey
            beginLearnedTopUp(readyBy: unplug)
            return nil
        }
        let start = unplug.addingTimeInterval(-UnplugPattern.leadTime(fromPercent: min(percent, chargeLimitPercent)))
        return start > now ? start : nil
    }

    private static let dayKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private func beginLearnedTopUp(readyBy: Date) {
        topUpRevertTask?.cancel()
        topUpRevertTask = nil
        let override = ChargeOverride(readyBy: readyBy, previousLimit: chargeLimitPercent)
        override.save()
        chargeOverride = override
        updateChargeLimit(100)
        TimelineStore.shared.record(kind: .topUpStarted,
            title: "Learned top-up started",
            subtitle: "Full by \(readyBy.formatted(date: .omitted, time: .shortened)), when you usually unplug")
        recentTimelineEvents = TimelineStore.shared.recentEvents(count: 10)
    }

    /// Tell the helper when to wake the Mac and allow charging (nil cancels).
    /// Only helpers from protocol v10 have the call.
    private func updateChargeResume(_ date: Date?) {
        guard date != scheduledChargeResume else { return }
        guard helperInstalled, !helperVersionMismatch else { return }
        scheduledChargeResume = date
        let client = helperClient
        Task {
            do {
                try await client.scheduleChargeResume(at: date)
            } catch {
                logger.error("scheduleChargeResume failed: \(error.localizedDescription, privacy: .public)")
                await MainActor.run { AppViewModel.shared?.scheduledChargeResume = nil }
            }
        }
    }

    // MARK: - Widget Commands

    /// A widget button was pressed (see `WidgetCommand`).
    func handleWidgetCommand(_ command: WidgetCommand) {
        switch command {
        case .toggleTopUp:
            if chargeOverride != nil {
                cancelChargeOverride()
            } else if chargeControlEnabled, isAdapterPluggedIn, chargeLimitPercent < 100 {
                startTopUp()
            }
        case .toggleDischarge:
            if supportsDischarge, chargeControlEnabled, !isDischargeDisabledByPolicy {
                updateDischargeEnabled(!dischargeEnabled)
            }
        }
        writeWidgetState()
        // The state write is queued; reload once it has landed.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private func loadPersistedOverride() {
        if let override = ChargeOverride.load() {
            if override.isExpired {
                updateChargeLimit(override.previousLimit)
                ChargeOverride.clear()
            } else {
                chargeOverride = override
            }
        }
    }

    // MARK: - Calibration

    func refreshCalibrationPreconditions() {
        let cal = CalibrationController(helperClient: helperClient)
        calibrationPreconditions = cal.checkPreconditions()
    }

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
        cal.onAbort = { reason in
            NotificationManager.shared.postCalibrationAborted(reason: reason)
        }
        let failure = cal.start()
        if let failure {
            calibrationPreconditions = failure
            // Resume normal charge control since calibration didn't start
            if chargeControlEnabled {
                startChargeControl()
            }
            return
        }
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
        cal.onAbort = { reason in
            NotificationManager.shared.postCalibrationAborted(reason: reason)
        }
        cal.resumeIfNeeded()
        calibrationController = cal
        isCalibrating = true
    }

    // MARK: - Benchmark

    /// Whether a benchmark can start right now (on battery, not already running).
    var canStartBenchmark: Bool {
        !isBenchmarking && (batteryStatus?.isACConnected == false)
    }

    func loadBenchmarkResults() {
        benchmarkResults = BenchmarkLog.shared.recentResults(count: 20)
    }

    func startBenchmark() {
        guard !isBenchmarking else { return }

        let ctrl = BenchmarkController()
        ctrl.onProgress = { [weak self] snapshot in
            Task { @MainActor in self?.benchmarkProgress = snapshot }
        }
        ctrl.onStateChange = { [weak self] state in
            Task { @MainActor in self?.handleBenchmarkState(state) }
        }

        if let reason = ctrl.start() {
            benchmarkMessage = reason
            return
        }

        benchmarkController = ctrl
        isBenchmarking = true
        benchmarkProgress = nil
        benchmarkMessage = nil
    }

    func cancelBenchmark() {
        benchmarkController?.cancel()
    }

    private func handleBenchmarkState(_ state: BenchmarkController.State) {
        switch state {
        case .running:
            isBenchmarking = true
        case .completed(let result):
            isBenchmarking = false
            benchmarkController = nil
            benchmarkProgress = nil
            benchmarkResults = BenchmarkLog.shared.recentResults(count: 20)
            let hours = Int(result.projectedRuntimeSeconds) / 3600
            let minutes = (Int(result.projectedRuntimeSeconds) % 3600) / 60
            benchmarkMessage = "Benchmark complete — projected runtime ~\(hours)h \(minutes)m on a full charge."
        case .aborted(let reason):
            isBenchmarking = false
            benchmarkController = nil
            benchmarkProgress = nil
            benchmarkMessage = reason
        }
    }

    // MARK: - Helper Management (SMJobBless)

    func installHelper() {
        showHelperInstallSheet = true
    }

    func confirmInstallHelper() {
        helperInstallError = nil

        var authRef: AuthorizationRef?
        var authItem = kSMRightBlessPrivilegedHelper.withCString { cStr in
            AuthorizationItem(name: cStr, valueLength: 0, value: nil, flags: 0)
        }

        var authRights = withUnsafeMutablePointer(to: &authItem) { ptr in
            AuthorizationRights(count: 1, items: ptr)
        }

        let authFlags: AuthorizationFlags = [.interactionAllowed, .preAuthorize, .extendRights]
        let status = AuthorizationCreate(&authRights, nil, authFlags, &authRef)

        guard status == errAuthorizationSuccess, let auth = authRef else {
            helperInstalled = false
            if status == errAuthorizationCanceled {
                helperInstallError = "Authorization was canceled. Click Install Helper to try again."
            } else {
                helperInstallError = "Authorization failed (OSStatus \(status))."
            }
            return
        }

        defer { AuthorizationFree(auth, [.destroyRights]) }

        var cfError: Unmanaged<CFError>?
        let success = SMJobBless(
            kSMDomainSystemLaunchd,
            BundleIDs.helper as CFString,
            auth,
            &cfError
        )

        if success {
            helperInstalled = true
            // Always reconnect and re-read the version: after a reinstall the
            // old "update available" notice stayed until the app relaunched.
            reconnectHelperWhenReady()
        } else {
            helperInstalled = false
            if let err = cfError?.takeRetainedValue() {
                helperInstallError = HelperInstallError.message(
                    code: CFErrorGetCode(err),
                    appIsTeamSigned: HelperInstallError.currentAppIsTeamSigned()
                )
            } else {
                helperInstallError = "Failed to install helper (unknown error)."
            }
        }
    }

    /// Wait for the newly-installed helper daemon to become reachable,
    /// then start charge control. launchd can take several seconds to
    /// register the job after SMJobBless, so back off for about 35 s in total;
    /// a 2.5 s window was too short and left the app unconnected until relaunch.
    private func reconnectHelperWhenReady() {
        Task { @MainActor in
            for attempt in 0..<12 {
                let delay = min(0.5 * Double(attempt + 1), 4.0)
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                helperClient.disconnect()
                helperClient.connect()
                if let version = try? await helperClient.getVersion() {
                    isConnected = true
                    helperVersion = "v\(version.version) (\(version.build))"
                    helperVersionMismatch = version.version < kWattlyHelperProtocolVersion
                    if experimentalEnabled && !chargeControlEnabled {
                        startChargeControl()
                    }
                    await refreshSessionInfo()
                    evaluateLearnedTopUp()
                    return
                }
            }
        }
    }

    func uninstallHelper() {
        Task {
            try? await helperClient.prepareForUninstall()
            // Remove the launchd job
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            process.arguments = ["remove", BundleIDs.helper]
            try? process.run()
            process.waitUntilExit()
            await MainActor.run {
                helperInstalled = false
                helperClient.disconnect()
                isConnected = false
            }
        }
    }

    func reinstallHelper() {
        Task {
            try? await helperClient.prepareForUninstall()
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            process.arguments = ["remove", BundleIDs.helper]
            try? process.run()
            process.waitUntilExit()
            await MainActor.run {
                helperInstalled = false
                helperClient.disconnect()
                isConnected = false
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            await MainActor.run {
                confirmInstallHelper()
            }
        }
    }

    func checkHelperStatus() {
        // Check if helper is reachable via XPC
        helperClient.connect()
        isConnected = helperClient.isConnected

        // Try to get version to confirm it's actually running
        Task {
            if let version = try? await helperClient.getVersion() {
                await MainActor.run {
                    helperInstalled = true
                    helperVersion = "v\(version.version) (\(version.build))"
                    helperVersionMismatch = version.version < kWattlyHelperProtocolVersion
                }
                await refreshSessionInfo()
            } else {
                await MainActor.run {
                    helperInstalled = false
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

    // MARK: - Widget State

    func writeWidgetState() {
        let state = WidgetSharedState(
            chargeLimitPercent: chargeLimitPercent,
            chargeControlEnabled: chargeControlEnabled,
            lastCalibrationDate: lastCalibrationDate,
            isHeatProtectionActive: controlState?.isHeatProtectionActive ?? false,
            isInhibiting: controlState?.isInhibiting ?? false,
            isDischarging: controlState?.isDischarging ?? false,
            controlStateDescription: controlState?.statusDescription,
            confidenceDegraded: controlState?.confidence == .degraded,
            batteryAge: batteryAge,
            updatedAt: .now
        )
        var full = state
        full.topUpActive = chargeOverride != nil
        full.dischargeEnabled = dischargeEnabled
        full.supportsDischarge = supportsDischarge
        full.save()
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

    // MARK: - Session Conflict

    func refreshSessionInfo() async {
        if let info = try? await helperClient.getSessionInfo() {
            await MainActor.run {
                sessionConflictInfo = info
            }
        }
    }

    func takeSessionControl() {
        // Re-send current charge limit to assert control
        controller?.limitPercent = chargeLimitPercent
        Task {
            await refreshSessionInfo()
        }
    }

    // MARK: - Schedule Management

    func saveScheduleEntry(_ entry: ScheduleEntry) {
        if let index = scheduleEntries.firstIndex(where: { $0.id == entry.id }) {
            scheduleEntries[index] = entry
        } else {
            scheduleEntries.append(entry)
        }
        ScheduleEntry.saveAll(scheduleEntries)
        scheduleController?.setEntries(scheduleEntries)
    }

    func removeScheduleEntry(_ id: UUID) {
        scheduleEntries.removeAll { $0.id == id }
        ScheduleEntry.saveAll(scheduleEntries)
        scheduleController?.setEntries(scheduleEntries)
    }

    func toggleScheduleEntry(_ id: UUID, enabled: Bool) {
        guard let index = scheduleEntries.firstIndex(where: { $0.id == id }) else { return }
        scheduleEntries[index].enabled = enabled
        ScheduleEntry.saveAll(scheduleEntries)
        scheduleController?.setEntries(scheduleEntries)
    }

    private func loadSchedules() {
        scheduleEntries = ScheduleEntry.loadAll()
    }

    private func startScheduleController() {
        let ctrl = ScheduleController()
        ctrl.batteryStatusProvider = {
            let reader = BatteryReader()
            if let status = try? reader.readStatus() {
                return (percent: status.currentPercent, minutesToFull: status.timeToFull)
            }
            return (percent: 100, minutesToFull: nil)
        }
        ctrl.onLimitChange = { [weak self] limit in
            Task { @MainActor in
                guard let self else { return }
                // Don't override active charge override (top-up, timed)
                guard self.chargeOverride == nil else { return }
                self.controller?.limitPercent = limit
            }
        }
        ctrl.onScheduleDeactivated = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.controller?.limitPercent = self.chargeLimitPercent
            }
        }
        ctrl.onActiveScheduleChange = { [weak self] entry in
            Task { @MainActor in
                self?.activeSchedule = entry
            }
        }
        ctrl.setEntries(scheduleEntries)
        ctrl.start()
        scheduleController = ctrl
    }

    // MARK: - Quit

    func onQuit() {
        defer { SharedContainer.flushWrites() }  // queued writes reach disk before exit
        liveSampleTask?.cancel()
        LiveHistory.shared.flush()
        scheduleController?.stop()
        if isCalibrating {
            calibrationController?.cancel()
        }
        if isBenchmarking {
            benchmarkController?.cancel()
        }
        if persistOnQuit {
            // Preserve SMC state but still clean up timers/monitors
            controller?.skipResetOnStop()
            controller?.stop()
            controller = nil
            return
        }
        if autoResetOnQuit {
            controller?.stop()
            controller = nil
            Task { try? await helperClient.resetToDefault() }
            SystemChargeLimit.shared.sync(target: nil)
        }
    }

    // MARK: - System charge limit

    /// Last target sent to macOS's own charge limit (outer nil: none yet).
    private var systemLimitTarget: Int??

    /// Mirror the effective limit into macOS's own charge limit where macOS
    /// supports one. It keeps holding without the helper or the app.
    private func syncSystemChargeLimit(limit: Int?) {
        let target = limit.flatMap { SystemChargeLimit.target(forLimit: $0, controlEnabled: true) }
        if let last = systemLimitTarget, last == target { return }
        systemLimitTarget = .some(target)
        Task.detached(priority: .utility) {
            SystemChargeLimit.shared.sync(target: target)
        }
    }
}
