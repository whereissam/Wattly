import SwiftUI
import WidgetKit
import AppIntents
import BatteryKit
import WattlyKit

// MARK: - Intents

/// Widget buttons can't reach the charge controller from the widget process,
/// so they hand the action to the running app (see `WidgetCommand`).
struct WidgetToggleTopUpIntent: AppIntent {
    static let title: LocalizedStringResource = "Top Up"
    static let description = IntentDescription("Start or stop charging to 100% once.")
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        WidgetCommand.toggleTopUp.post()
        return .result()
    }
}

struct WidgetToggleDischargeIntent: AppIntent {
    static let title: LocalizedStringResource = "Discharge"
    static let description = IntentDescription("Turn Automatic Discharge on or off.")
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        WidgetCommand.toggleDischarge.post()
        return .result()
    }
}

// MARK: - Widget

struct ChargeControlsWidget: Widget {
    let kind = "ChargeControls"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BatteryTimelineProvider()) { entry in
            ChargeControlsView(entry: entry)
        }
        .configurationDisplayName("Charge Controls")
        .description("Battery and limit, with Top Up and Discharge buttons.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct ChargeControlsView: View {
    let entry: BatteryEntry
    @Environment(\.widgetFamily) private var family

    private var shared: WidgetSharedState? { entry.sharedState }
    private var percent: Int { entry.status?.currentPercent ?? 0 }
    private var limit: Int? { shared?.chargeControlEnabled == true ? shared?.chargeLimitPercent : nil }
    private var topUpOn: Bool { shared?.topUpActive == true }
    private var dischargeOn: Bool { shared?.dischargeEnabled == true }
    private var canDischarge: Bool { shared?.supportsDischarge == true && shared?.chargeControlEnabled == true }

    var body: some View {
        Group {
            if family == .systemMedium {
                HStack(spacing: 16) {
                    summary.frame(maxWidth: .infinity, alignment: .leading)
                    buttons.frame(width: 150)
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    summary
                    Spacer(minLength: 0)
                    buttons
                }
            }
        }
        .containerBackground(for: .widget) { WidgetGradientBackground() }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(percent)%")
                .font(.system(size: family == .systemMedium ? 34 : 28, weight: .semibold, design: .rounded))
                .monospacedDigit()
            bar
            Text(statusLine)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    /// Charge with the limit marked, like the popover's bar.
    private var bar: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.12))
                Capsule().fill(Color(red: 0.36, green: 0.78, blue: 0.45))
                    .frame(width: w * CGFloat(min(max(percent, 0), 100)) / 100)
                if let limit {
                    Capsule().fill(.white)
                        .frame(width: 3, height: 12)
                        .offset(x: w * CGFloat(limit) / 100 - 1.5)
                }
            }
        }
        .frame(height: 8)
    }

    private var statusLine: String {
        if topUpOn { return String(localized: "Topping up to 100%") }
        if let limit { return String(localized: "Limit \(limit)%") }
        return String(localized: "Charge control off")
    }

    private var buttons: some View {
        VStack(spacing: 6) {
            Button(intent: WidgetToggleTopUpIntent()) {
                buttonLabel("Top Up", icon: "bolt.fill", isOn: topUpOn)
            }
            .buttonStyle(.plain)
            .tint(topUpOn ? .green : .primary)
            .disabled(shared?.chargeControlEnabled != true)

            if shared?.supportsDischarge == true {
                Button(intent: WidgetToggleDischargeIntent()) {
                    buttonLabel("Discharge", icon: "arrow.down", isOn: dischargeOn)
                }
                .buttonStyle(.plain)
                .disabled(!canDischarge)
            }
        }
    }

    private func buttonLabel(_ title: LocalizedStringKey, icon: String, isOn: Bool) -> some View {
        Label(title, systemImage: icon)
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .foregroundStyle(isOn ? Color.black : Color.primary)
            .background(isOn ? AnyShapeStyle(Color(red: 0.36, green: 0.78, blue: 0.45)) : AnyShapeStyle(.primary.opacity(0.1)),
                        in: Capsule())
    }
}
