import Foundation
import AidenteKit

/// First-week drip notification tips to build user confidence.
/// Fires at Day 1, Day 3, and Day 7 after onboarding, then auto-disables.
/// Must be called from the main thread (not concurrent-safe by design).
final class DripTips: @unchecked Sendable {

    static let shared = DripTips()

    private let defaults = UserDefaults.standard

    private static let enabledKey = "dripTipsEnabled"
    private static let startDateKey = "dripTipsStartDate"
    private static let firedKeysPrefix = "dripTipFired."

    private init() {}

    /// Enable drip tips (called during onboarding).
    func enable() {
        defaults.set(true, forKey: Self.enabledKey)
        if defaults.object(forKey: Self.startDateKey) == nil {
            defaults.set(Date(), forKey: Self.startDateKey)
        }
    }

    /// Disable drip tips.
    func disable() {
        defaults.set(false, forKey: Self.enabledKey)
    }

    var isEnabled: Bool {
        defaults.bool(forKey: Self.enabledKey)
    }

    /// Evaluate and fire drip tips based on days since onboarding.
    /// Call this once per app launch from the main thread.
    func evaluate(chargeLimitPercent: Int) {
        guard isEnabled else { return }
        guard let startDate = defaults.object(forKey: Self.startDateKey) as? Date else { return }

        let daysSinceStart = Calendar.current.dateComponents([.day], from: startDate, to: Date()).day ?? 0

        // Auto-disable after 8 days
        if daysSinceStart > 7 {
            disable()
            return
        }

        // Day 1: Welcome tip
        if daysSinceStart >= 1 {
            fireIfNew(key: "day1") {
                NotificationManager.shared.postSmartAlert(
                    title: "Aidente is protecting your battery",
                    body: "Your charge limit is set to \(chargeLimitPercent)%. Your battery will thank you."
                )
            }
        }

        // Day 3: Progress tip
        if daysSinceStart >= 3 {
            fireIfNew(key: "day3") {
                let stress = StressScoreEngine.shared.todayScore()
                let hoursAbove90 = stress.hoursAbove90
                NotificationManager.shared.postSmartAlert(
                    title: "Your first few days with Aidente",
                    body: String(format: "Your battery spent %.0fh above 90%% today \u{2014} %@",
                                 hoursAbove90,
                                 hoursAbove90 < 1 ? "great!" : "consider lowering your limit.")
                )
            }
        }

        // Day 7: Weekly summary
        if daysSinceStart >= 7 {
            fireIfNew(key: "day7") {
                let stress = StressScoreEngine.shared.todayScore()
                NotificationManager.shared.postSmartAlert(
                    title: "Your first week with Aidente",
                    body: "Battery stress today: \(stress.level.displayName). Check your Activity timeline for details."
                )
            }
        }
    }

    private func fireIfNew(key: String, action: () -> Void) {
        let fullKey = Self.firedKeysPrefix + key
        guard !defaults.bool(forKey: fullKey) else { return }
        defaults.set(true, forKey: fullKey)
        action()
    }
}
