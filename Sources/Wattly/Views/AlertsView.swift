import SwiftUI
import WattlyKit

/// Configure alert rules (thermal pressure, CPU throttle, battery temperature) and
/// review recently fired alerts. Alerts fire macOS notifications and run whenever the
/// app is open — no helper required.
///
/// Built from the same pieces as the Safety page (pill switches, grouped cards,
/// value steppers) rather than stock segmented controls and tick-mark sliders.
struct AlertsView: View {
    @ObservedObject private var controller = AlertsController.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                overviewSection
                Divider()
                rulesSection
                Divider()
                recentEventsSection
            }
            .padding(24)
        }
        .navigationTitle("Alerts")
    }

    // MARK: - Overview

    private var overviewSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionToggleRow(
                Image(systemName: "bell.badge"),
                "Enable alerts",
                tooltip: "Watch thermal pressure, CPU throttling, and battery temperature; notify when a rule fires.",
                isOn: $controller.enabled
            )

            if !controller.enabled {
                StatusPill(text: "Alerts deactivated.", color: .secondary)
            } else if let input = controller.lastInput {
                HStack(spacing: 10) {
                    readingTile(
                        icon: "thermometer.medium",
                        label: "Thermal pressure",
                        value: ThermalPressureLevel.name(for: input.thermalPressureSeverity),
                        tint: input.thermalPressureSeverity >= 3 ? .red
                            : input.thermalPressureSeverity >= 2 ? .orange : .primary
                    )
                    readingTile(
                        icon: "cpu",
                        label: "CPU speed",
                        value: input.cpuSpeedLimitPercent.map { "\($0)%" } ?? "—",
                        tint: (input.cpuSpeedLimitPercent ?? 100) < 50 ? .red
                            : (input.cpuSpeedLimitPercent ?? 100) < 100 ? .orange : .primary
                    )
                    readingTile(
                        icon: "battery.100percent",
                        label: "Battery",
                        value: input.batteryTemperatureC.map { String(format: "%.0f°C", $0) } ?? "—",
                        tint: (input.batteryTemperatureC ?? 0) >= 45 ? .red
                            : (input.batteryTemperatureC ?? 0) >= 40 ? .orange : .primary
                    )
                }
            } else {
                StatusPill(text: "Waiting for the first reading…", color: .secondary)
            }
        }
    }

    /// A reading in a subtle tile. Colour only appears when the reading is out of the normal range.
    private func readingTile(icon: String, label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .scaledFont(.caption, weight: .medium)
                    .frame(width: 16)
                Text(localized: label)
                    .scaledFont(.caption)
            }
            .foregroundStyle(.secondary)
            Text(localized: value)
                .scaledFont(.title3, weight: .semibold, monospacedDigit: true)
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(.subtle)
    }

    private func L(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }

    // MARK: - Rules

    private var rulesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .lastTextBaseline) {
                SectionHeader(Image(systemName: "list.bullet"), "Rules")
                Spacer()
                Menu {
                    ForEach(AlertMetric.allCases, id: \.self) { metric in
                        Button(L(metric.displayName)) { controller.addRule(metric: metric) }
                    }
                } label: {
                    Label("Add rule", systemImage: "plus")
                        .scaledFont(.callout)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            if controller.rules.isEmpty {
                StatusPill(text: "No rules. Add one to start watching.", color: .secondary)
            } else {
                ForEach($controller.rules) { $rule in
                    ruleCard($rule)
                }
            }
        }
    }

    private func ruleCard(_ rule: Binding<AlertRule>) -> some View {
        GroupedCard {
            HStack(spacing: 10) {
                Image(systemName: icon(for: rule.wrappedValue.metric))
                    .scaledFont(size: 15, weight: .medium)
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(localized: rule.wrappedValue.name)
                        .scaledFont(.body, weight: .semibold)
                    Text(summary(for: rule.wrappedValue))
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                // PillToggleStyle draws its label even under labelsHidden(); name it for VoiceOver only.
                Toggle("", isOn: rule.enabled)
                    .toggleStyle(.pill)
                    .labelsHidden()
                    .accessibilityLabel("Enabled")
            }

            Divider()

            Group {
                thresholdRow(rule)

                settingRow("Notify when cleared") {
                    Toggle("", isOn: rule.resolve)
                        .toggleStyle(.pill)
                        .labelsHidden()
                        .accessibilityLabel("Notify when cleared")
                }

                settingRow("Cooldown") {
                    ValueStepper(
                        value: Binding(
                            get: { rule.wrappedValue.cooldownSeconds / 60 },
                            set: { rule.wrappedValue.cooldownSeconds = max(0, $0) * 60 }
                        ),
                        range: 0...60,
                        step: 1,
                        label: { String(localized: "\(Int($0)) min") }
                    )
                }

                HStack {
                    Spacer()
                    Button(role: .destructive) {
                        controller.deleteRule(rule.wrappedValue)
                    } label: {
                        Label("Delete rule", systemImage: "trash")
                            .scaledFont(.caption)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }
            }
            .disabled(!rule.wrappedValue.enabled)
            .opacity(rule.wrappedValue.enabled ? 1 : 0.5)
        }
    }

    @ViewBuilder
    private func thresholdRow(_ rule: Binding<AlertRule>) -> some View {
        switch rule.wrappedValue.metric {
        case .thermalPressure:
            settingRow("Fire at") {
                PillSegmentedPicker(
                    selection: Binding(
                        get: { Int(rule.wrappedValue.threshold) },
                        set: { rule.wrappedValue.threshold = Double($0) }
                    ),
                    options: [1, 2, 3],
                    label: { ThermalPressureLevel.name(for: $0) }
                )
            }
        case .cpuThrottle:
            settingRow("Fire below") {
                ValueStepper(value: rule.threshold, range: 10...100, step: 5,
                             label: { "\(Int($0))%" })
            }
        case .batteryTemperature:
            settingRow("Fire above") {
                ValueStepper(value: rule.threshold, range: 30...50, step: 1,
                             label: { String(format: "%.0f°C", $0) })
            }
        }
    }

    /// Label on the left, control on the right — the same shape as every settings row.
    private func settingRow<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 12) {
            Text(localized: title)
                .scaledFont(.callout)
            Spacer(minLength: 12)
            control()
        }
    }

    private func icon(for metric: AlertMetric) -> String {
        switch metric {
        case .thermalPressure: return "thermometer.medium"
        case .cpuThrottle: return "cpu"
        case .batteryTemperature: return "battery.100percent"
        }
    }

    /// One line saying what the rule does with its current threshold.
    private func summary(for rule: AlertRule) -> String {
        switch rule.metric {
        case .thermalPressure:
            return String(localized: "When thermal pressure reaches \(L(ThermalPressureLevel.name(for: Int(rule.threshold))))")
        case .cpuThrottle:
            return String(localized: "When CPU speed drops below \(Int(rule.threshold))%")
        case .batteryTemperature:
            return String(localized: "When the battery is above \(Int(rule.threshold))°C")
        }
    }

    // MARK: - Recent events

    private var recentEventsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .lastTextBaseline) {
                SectionHeader(Image(systemName: "clock.arrow.circlepath"), "Recent alerts")
                Spacer()
                if !controller.recentEvents.isEmpty {
                    Button("Clear") { controller.clearEvents() }
                        .buttonStyle(.borderless)
                        .scaledFont(.callout)
                }
            }

            if controller.recentEvents.isEmpty {
                StatusPill(text: "No alerts fired yet.", color: .secondary)
            } else {
                GroupedCard {
                    ForEach(Array(controller.recentEvents.enumerated()), id: \.element.id) { index, event in
                        if index > 0 { Divider() }
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Image(systemName: event.kind == .fired
                                  ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .scaledFont(.callout)
                                .foregroundStyle(event.kind == .fired ? .orange : .green)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(event.reason)
                                    .scaledFont(.callout)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(event.timestamp.formatted(date: .abbreviated, time: .standard))
                                    .scaledFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                }
            }
        }
    }
}
