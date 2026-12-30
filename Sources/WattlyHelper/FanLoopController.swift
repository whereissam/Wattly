import Foundation
import WattlyKit

/// Always-on fan control loop. Runs as root in the helper at a 1 s cadence.
///
/// Each tick: read temperatures → evaluate the thermal safety guard → apply the active
/// policy (auto / manual RPM / curve) or force fans back to system control when the guard
/// trips. The guard cannot be disabled and treats "no readable temperature while under
/// manual control" as unsafe. On startup it reconciles crash residue; on shutdown the
/// daemon restores system fan control (see Watchdog.resetToSafeState).
final class FanLoopController: @unchecked Sendable {
    static let shared = FanLoopController()

    private let queue = DispatchQueue(label: "\(BundleIDs.helper).fanloop")
    private let lock = NSLock()

    private let smc: SMCClient?
    private let capabilities: FanCapabilities
    private let controller: FanController?

    // State below is confined to `queue` except `policy`/`latch` snapshots guarded by `lock`.
    private var curveEngine = FanCurveEngine()
    private var safetyGuard = FanSafetyGuard()
    private var policy: FanControlPolicy = .auto
    private var lastSafetyReason: String?
    private var timer: DispatchSourceTimer?

    private init() {
        let client = try? SMCClient()
        self.smc = client
        if let client {
            let caps = FanCapabilityDetector().detect(using: client)
            self.capabilities = caps
            self.controller = caps.hasControllableFans ? FanController(backend: client, capabilities: caps) : nil
        } else {
            self.capabilities = FanCapabilities()
            self.controller = nil
        }
    }

    /// Whether this Mac has controllable fans (false on a MacBook Air).
    var hasControllableFans: Bool { controller != nil }

    func start() {
        queue.async { [self] in
            reconcileOnStartup()
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + 1.0, repeating: 1.0)
            t.setEventHandler { [weak self] in self?.tick() }
            t.resume()
            timer = t
        }
        AuditLog.shared.log(action: "fan_loop_started",
                            key: "fans=\(capabilities.fans.count) ftst=\(capabilities.ftstAvailable)")
    }

    /// Set the active policy. Throws if the machine has no controllable fans.
    func setPolicy(_ newPolicy: FanControlPolicy) throws {
        guard controller != nil else {
            throw FanControlError.unsupported("This Mac has no controllable fans.")
        }
        lock.lock()
        policy = newPolicy
        lock.unlock()
        // Reset curve smoothing state on policy change and apply immediately.
        queue.async { [self] in
            curveEngine = FanCurveEngine()
            tick()
        }
        AuditLog.shared.log(action: "set_fan_policy", key: newPolicy.label)
    }

    /// Build a snapshot for the UI. Safe to call from any thread.
    func snapshot() -> FanInfoSnapshot {
        queue.sync { [self] in
            let samples = readTemperatureSamples()
            let aggregated = try? FanCurveEngine.aggregate(samples: samples)
            lock.lock()
            let currentPolicy = policy
            let latched = safetyGuard.isLatched
            let reason = lastSafetyReason
            lock.unlock()
            return FanInfoSnapshot(
                capabilities: capabilities,
                fans: controller?.status() ?? [],
                temperatures: samples,
                aggregatedTemperature: aggregated,
                safetyLatched: latched,
                safetyReason: reason,
                policy: currentPolicy
            )
        }
    }

    /// Force all fans back to system control immediately. Called on shutdown / watchdog reset.
    func emergencyRestoreToAuto() {
        queue.sync { [self] in restoreAuto() }
    }

    // MARK: - Loop

    private func tick() {
        guard let controller else { return }
        lock.lock()
        let currentPolicy = policy
        lock.unlock()

        let samples = readTemperatureSamples()
        let manualActive = currentPolicy.isManualControl

        lock.lock()
        let decision = safetyGuard.evaluate(samples: samples, manualPolicyActive: manualActive)
        lastSafetyReason = decision.reason
        lock.unlock()

        if decision.forceAuto {
            if let reason = decision.reason {
                AuditLog.shared.log(action: "fan_safety_guard", result: reason)
            }
            restoreAuto()
            return
        }

        do {
            switch currentPolicy {
            case .auto:
                try ensureAuto(controller)
            case .manual(let rpm):
                try applyManual(controller, rpm: rpm)
            case .curve(let curve):
                var engine = curveEngine
                let evaluation = try engine.evaluate(curve: curve, samples: samples, now: Date())
                curveEngine = engine
                try applyManual(controller, rpm: evaluation.targetRPM)
            }
            lastApplyError = nil
        } catch {
            // The loop ticks every second: log a failure when it first
            // appears or changes, and at most once every 10 minutes while
            // it repeats, instead of filling the audit log.
            let message = "error: \(error)"
            let now = Date()
            if message != lastApplyError || now.timeIntervalSince(lastApplyErrorLogged) >= 600 {
                AuditLog.shared.log(action: "fan_apply", result: message)
                lastApplyErrorLogged = now
            }
            lastApplyError = message
        }
    }

    /// Last fan_apply error and when it was written to the audit log.
    private var lastApplyError: String?
    private var lastApplyErrorLogged = Date.distantPast

    private func applyManual(_ controller: FanController, rpm: Double) throws {
        for fan in capabilities.fans {
            _ = try controller.setManual(index: fan.index, rpm: clampRPM(rpm, fan: fan))
        }
    }

    private func ensureAuto(_ controller: FanController) throws {
        let fans = capabilities.fans
        for (offset, fan) in fans.enumerated() {
            let status = try? controller.status(index: fan.index)
            // Only undo manual control. On Apple Silicon the fan's normal mode
            // is `system` (3), not `auto` (0); writing 0 on every tick failed
            // with an SMC error and filled the audit log.
            if status?.mode == .manual {
                try controller.setAuto(index: fan.index, otherManualFansRemaining: offset < fans.count - 1)
            }
        }
    }

    private func restoreAuto() {
        guard let controller else { return }
        let fans = capabilities.fans
        for (offset, fan) in fans.enumerated() {
            try? controller.setAuto(index: fan.index, otherManualFansRemaining: offset < fans.count - 1)
        }
        try? controller.clearFtstIfSet()
    }

    private func reconcileOnStartup() {
        guard let controller else { return }
        var fanModes: [Int: UInt8] = [:]
        for fan in capabilities.fans {
            if let raw = (try? controller.status(index: fan.index))?.rawMode {
                fanModes[fan.index] = raw
            }
        }
        let ftst: UInt8? = capabilities.ftstAvailable ? (try? smc?.readValue("Ftst").bytes.first ?? nil) ?? nil : nil
        let shouldRestore = FanStartupReconciler().shouldRestoreAuto(
            hasLocalManualPolicy: false,  // policy always starts at .auto
            fanModes: fanModes,
            ftstValue: ftst
        )
        if shouldRestore {
            AuditLog.shared.log(action: "fan_startup_reconcile", result: "restoring system fan control")
            restoreAuto()
        }
    }

    // MARK: - Sensors

    private func readTemperatureSamples() -> [FanTemperatureSample] {
        guard let smc else { return [] }
        var samples: [FanTemperatureSample] = []
        for key in capabilities.temperatureKeys {
            guard
                let value = try? smc.readValue(key),
                let celsius = value.decoded?.doubleValue,
                celsius > 1, celsius < 125  // drop disconnected/garbage readings
            else {
                continue
            }
            samples.append(FanTemperatureSample(sensor: key, celsius: celsius))
        }
        return samples
    }

    private func clampRPM(_ rpm: Double, fan: FanCapability) -> Double {
        var clamped = rpm
        if let minValue = try? smc?.readValue(fan.minimumKey).decoded?.doubleValue ?? nil, clamped < minValue {
            clamped = minValue
        }
        if let maxValue = try? smc?.readValue(fan.maximumKey).decoded?.doubleValue ?? nil, clamped > maxValue {
            clamped = maxValue
        }
        return max(0, clamped)
    }
}
