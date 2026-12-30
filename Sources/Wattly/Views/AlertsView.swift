import SwiftUI
import WattlyKit

/// Configure alert rules (thermal pressure, CPU throttle, battery temperature) and
/// review recently fired alerts. Alerts fire macOS notifications and run whenever the
/// app is open — no helper required.
struct AlertsView: View {
    @ObservedObject private var controller = AlertsController.shared
    @Environment(\.fontScale) private var fontScale

    /// Width of the label column in a rule card, so the segmented control and
    /// the sliders start at the same x.
    private var ruleLabelWidth: CGFloat { 88 * fontScale }

    var body: some View {
        ZStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    headerCard
                    rulesSection
                    recentEventsSection
                }
                .padding(20)
            }
        }
        .navigationTitle("Alerts")
    }

    // MARK: - Header

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Enable alerts")
                        .scaledFont(.headline)
                    Text("Watch thermal pressure, CPU throttling, and battery temperature; notify when a rule fires.")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Toggle("Enable alerts", isOn: $controller.enabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            if let input = controller.lastInput {
                Divider()
                HStack(spacing: 16) {
                    liveStat("Thermal pressure", ThermalPressureLevel.name(for: input.thermalPressureSeverity))
                    liveStat("CPU speed", input.cpuSpeedLimitPercent.map { "\($0)%" } ?? "—")
                    liveStat("Battery", input.batteryTemperatureC.map { String(format: "%.0f°C", $0) } ?? "—")
                }
            }
        }
        .glassCard(.prominent, tint: .blue)
    }

    private func liveStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(localized: label)
                .scaledFont(.caption2, weight: .semibold)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text(localized: value)
                .scaledFont(.title3, weight: .semibold, monospacedDigit: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func L(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }

    // MARK: - Rules

    private var rulesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Rules")
                    .scaledFont(.headline)
                Spacer()
                Menu {
                    ForEach(AlertMetric.allCases, id: \.self) { metric in
                        Button(LocalizedStringKey(metric.displayName)) { controller.addRule(metric: metric) }
                    }
                } label: {
                    Label("Add rule", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            if controller.rules.isEmpty {
                Text("No rules. Add one to start watching.")
                    .scaledFont(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach($controller.rules) { $rule in
                    ruleRow($rule)
                }
            }
        }
        .glassCard(.standard)
    }

    @ViewBuilder
    private func ruleRow(_ rule: Binding<AlertRule>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(localized: rule.wrappedValue.name)
                        .scaledFont(.body, weight: .semibold)
                    // Skip the metric line when it would just repeat the name
                    // (e.g. zh-Hant "CPU 降頻" for both).
                    if L(rule.wrappedValue.metric.displayName) != L(rule.wrappedValue.name) {
                        Text(localized: rule.wrappedValue.metric.displayName)
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Toggle("Enabled", isOn: rule.enabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                Button(role: .destructive) {
                    controller.deleteRule(rule.wrappedValue)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
            }

            thresholdControl(rule)

            HStack(spacing: 8) {
                Toggle("Notify when cleared", isOn: rule.resolve)
                    .toggleStyle(.checkbox)
                    .scaledFont(.callout)
                Spacer()
                Text("Cooldown \(Int(rule.wrappedValue.cooldownSeconds / 60)) min")
                    .scaledFont(.callout, monospacedDigit: true)
                    .foregroundStyle(.secondary)
                Stepper("", value: Binding(
                    get: { rule.wrappedValue.cooldownSeconds / 60 },
                    set: { rule.wrappedValue.cooldownSeconds = max(0, $0) * 60 }
                ), in: 0...60, step: 1)
                .labelsHidden()
            }
        }
        .padding(14)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .opacity(rule.wrappedValue.enabled ? 1 : 0.55)
    }

    @ViewBuilder
    private func thresholdControl(_ rule: Binding<AlertRule>) -> some View {
        switch rule.wrappedValue.metric {
        case .thermalPressure:
            controlRow("Fire at") {
                Picker("Fire at", selection: Binding(
                    get: { Int(rule.wrappedValue.threshold) },
                    set: { rule.wrappedValue.threshold = Double($0) }
                )) {
                    Text("Fair").tag(1)
                    Text("Serious").tag(2)
                    Text("Critical").tag(3)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }
        case .cpuThrottle:
            sliderControl(
                title: "Fire below",
                value: rule.threshold,
                range: 10...100,
                step: 5,
                format: { "\(Int($0))%" }
            )
        case .batteryTemperature:
            sliderControl(
                title: "Fire above",
                value: rule.threshold,
                range: 30...50,
                step: 1,
                format: { String(format: "%.0f°C", $0) }
            )
        }
    }

    private func sliderControl(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        format: @escaping (Double) -> String
    ) -> some View {
        controlRow(title) {
            HStack(spacing: 12) {
                Slider(value: value, in: range, step: step)
                Text(format(value.wrappedValue))
                    .scaledFont(.callout, weight: .semibold, monospacedDigit: true)
                    .frame(width: 56 * fontScale, alignment: .trailing)
            }
        }
    }

    /// A rule setting: secondary label in a fixed-width column, control filling the rest.
    private func controlRow<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 12) {
            Text(localized: title)
                .scaledFont(.callout)
                .foregroundStyle(.secondary)
                .frame(width: ruleLabelWidth, alignment: .leading)
            control()
        }
    }

    // MARK: - Recent events

    private var recentEventsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recent alerts")
                    .scaledFont(.headline)
                Spacer()
                if !controller.recentEvents.isEmpty {
                    Button("Clear") { controller.clearEvents() }
                        .buttonStyle(.borderless)
                        .scaledFont(.caption)
                }
            }

            if controller.recentEvents.isEmpty {
                Text("No alerts fired yet.")
                    .scaledFont(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(controller.recentEvents) { event in
                    HStack(alignment: .top, spacing: 10) {
                        Circle()
                            .fill(event.kind == .fired ? Color.orange : Color.green)
                            .frame(width: 8, height: 8)
                            .padding(.top, 5)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.reason)
                                .scaledFont(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(event.timestamp.formatted(date: .abbreviated, time: .standard))
                                .scaledFont(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            }
        }
        .glassCard(.standard)
    }
}
