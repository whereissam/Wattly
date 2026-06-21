import Foundation
import AidenteKit

/// App-side alert engine runner. Evaluates configured rules against live telemetry
/// (thermal pressure, CPU throttle, battery temperature) on a 5 s cadence and posts
/// macOS notifications when rules fire/resolve. Runs whenever the app is open — no
/// helper required, since every input is an unprivileged read.
@MainActor
final class AlertsController: ObservableObject {
    static let shared = AlertsController()

    @Published var rules: [AlertRule] {
        didSet { AlertRulesStore.save(rules) }
    }
    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "alertsEnabled") }
    }
    @Published private(set) var recentEvents: [AlertEvent] = []
    @Published private(set) var lastInput: AlertConditionInput?

    private var engine = AlertEngine()
    private let powerReader: PowerReader?
    private let batteryReader = BatteryReader()
    private var pollTask: Task<Void, Never>?

    private init() {
        rules = AlertRulesStore.load()
        enabled = UserDefaults.standard.object(forKey: "alertsEnabled") as? Bool ?? true
        if let client = try? SMCClient() {
            powerReader = PowerReader(backend: client)
        } else {
            powerReader = nil
        }
    }

    func start() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
    }

    func addRule(metric: AlertMetric) {
        rules.append(AlertRule(name: metric.displayName, metric: metric, threshold: metric.defaultThreshold))
    }

    func deleteRule(_ rule: AlertRule) {
        rules.removeAll { $0.id == rule.id }
    }

    func clearEvents() {
        recentEvents.removeAll()
    }

    private func tick() async {
        guard enabled else { return }

        // pmset fork + SMC reads off the main actor; battery temp via IOKit is cheap.
        let reader = powerReader
        let snapshot = await Task.detached(priority: .utility) { reader?.snapshot() }.value
        let batteryTemp = (try? batteryReader.readStatus())?.temperature

        let input = AlertConditionInput(
            thermalPressureSeverity: snapshot?.thermalPressure.severity ?? 0,
            cpuSpeedLimitPercent: snapshot?.cpu.speedLimitPercent,
            batteryTemperatureC: batteryTemp
        )
        lastInput = input

        let events = engine.evaluate(rules: rules, input: input, now: Date())
        for event in events {
            recentEvents.insert(event, at: 0)
            post(event)
        }
        if recentEvents.count > 50 {
            recentEvents = Array(recentEvents.prefix(50))
        }
    }

    private func post(_ event: AlertEvent) {
        let title = event.kind == .fired ? "Alert: \(event.ruleName)" : "Resolved: \(event.ruleName)"
        NotificationManager.shared.postSmartAlert(title: title, body: event.reason)
    }
}
