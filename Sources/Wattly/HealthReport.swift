import Foundation
import WattlyKit

/// Periodic (weekly or monthly) battery health summary notification.
/// Composes the locally-collected history into a single digest and fires it at
/// most once per chosen interval. Opt-in; gated by the global notifications toggle.
/// Call `evaluate()` at launch and on power events — it returns early until due.
final class HealthReport: @unchecked Sendable {

    static let shared = HealthReport()

    private let defaults = UserDefaults.standard

    private static let enabledKey = "healthReportEnabled"
    private static let intervalKey = "healthReportInterval"
    private static let lastFiredKey = "healthReportLastFired"

    enum Interval: String {
        case weekly
        case monthly

        var days: Int { self == .weekly ? 7 : 30 }
        var label: String { self == .weekly ? "week" : "month" }
    }

    private init() {}

    private var isEnabled: Bool { defaults.bool(forKey: Self.enabledKey) }

    private var interval: Interval {
        Interval(rawValue: defaults.string(forKey: Self.intervalKey) ?? "") ?? .weekly
    }

    /// Fire the report if enabled and the interval has elapsed since the last one.
    func evaluate() {
        guard isEnabled else { return }
        let now = Date()
        let interval = self.interval

        if let last = defaults.object(forKey: Self.lastFiredKey) as? Date {
            let days = Calendar.current.dateComponents([.day], from: last, to: now).day ?? 0
            guard days >= interval.days else { return }
        }

        guard let (title, body) = buildSummary(interval: interval) else {
            // Not enough data yet — set a baseline so the clock starts now.
            if defaults.object(forKey: Self.lastFiredKey) == nil {
                defaults.set(now, forKey: Self.lastFiredKey)
            }
            return
        }

        NotificationManager.shared.postHealthReport(title: title, body: body)
        defaults.set(now, forKey: Self.lastFiredKey)
    }

    /// Build a digest from battery history, stress scores, and charge sessions.
    /// Returns nil when there's no meaningful data to report.
    private func buildSummary(interval: Interval) -> (title: String, body: String)? {
        let days = interval.days
        let history = BatteryHistory.shared
        let healthDelta = history.healthDelta(days: days)
        let cyclesDelta = history.cyclesDelta(days: days)
        let avgStress = StressScoreEngine.shared.averageScore(days: days)

        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let sessions = ChargeSessionLog.shared.allSessions.filter { $0.end >= cutoff }.count

        guard healthDelta != nil || cyclesDelta != nil || avgStress != nil || sessions > 0 else {
            return nil
        }

        var parts: [String] = []
        if let d = healthDelta { parts.append(String(format: "health %+.1f%%", d)) }
        if let c = cyclesDelta, c > 0 { parts.append("+\(c) cycle\(c == 1 ? "" : "s")") }
        if let s = avgStress { parts.append("avg stress \(stressLabel(s))") }
        if sessions > 0 { parts.append("\(sessions) charge session\(sessions == 1 ? "" : "s")") }

        return (
            title: "Your battery this \(interval.label)",
            body: parts.joined(separator: " \u{00B7} ")
        )
    }

    private func stressLabel(_ score: Int) -> String {
        switch score {
        case ..<31: return "Low"
        case ..<61: return "Medium"
        default: return "High"
        }
    }
}
