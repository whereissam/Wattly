import SwiftUI
import WattlyKit

/// Configure alert rules (thermal pressure, CPU throttle, battery temperature) and
/// review recently fired alerts. Alerts fire macOS notifications and run whenever the
/// app is open — no helper required.
struct AlertsView: View {
    @ObservedObject private var controller = AlertsController.shared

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
            Toggle(isOn: $controller.enabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Enable alerts")
                        .scaledFont(.headline)
                    Text("Watch thermal pressure, CPU throttling, and battery temperature; notify when a rule fires.")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)

            if let input = controller.lastInput {
                Divider()
                HStack(spacing: 16) {
                    liveStat("Thermal", ThermalPressureLevel.name(for: input.thermalPressureSeverity))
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
            Text(value)
                .scaledFont(.title3, weight: .semibold, monospacedDigit: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Toggle("", isOn: rule.enabled).labelsHidden().toggleStyle(.switch)
                VStack(alignment: .leading, spacing: 2) {
                    Text(rule.wrappedValue.name)
                        .scaledFont(.callout, weight: .semibold)
                    Text(localized: rule.wrappedValue.metric.displayName)
                        .scaledFont(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(role: .destructive) {
                    controller.deleteRule(rule.wrappedValue)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
            }

            thresholdControl(rule)

            HStack {
                Toggle("Notify when cleared", isOn: rule.resolve)
                    .toggleStyle(.checkbox)
                    .scaledFont(.caption)
                Spacer()
                Text("Cooldown \(Int(rule.wrappedValue.cooldownSeconds / 60)) min")
                    .scaledFont(.caption2)
                    .foregroundStyle(.secondary)
                Stepper("", value: Binding(
                    get: { rule.wrappedValue.cooldownSeconds / 60 },
                    set: { rule.wrappedValue.cooldownSeconds = max(0, $0) * 60 }
                ), in: 0...60, step: 1)
                .labelsHidden()
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .opacity(rule.wrappedValue.enabled ? 1 : 0.55)
    }

    @ViewBuilder
    private func thresholdControl(_ rule: Binding<AlertRule>) -> some View {
        switch rule.wrappedValue.metric {
        case .thermalPressure:
            Picker("Fire at", selection: Binding(
                get: { Int(rule.wrappedValue.threshold) },
                set: { rule.wrappedValue.threshold = Double($0) }
            )) {
                Text("Fair").tag(1)
                Text("Serious").tag(2)
                Text("Critical").tag(3)
            }
            .pickerStyle(.segmented)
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
        HStack(spacing: 12) {
            Text(localized: title)
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
            Slider(value: value, in: range, step: step)
            Text(format(value.wrappedValue))
                .scaledFont(.caption, weight: .semibold, monospacedDigit: true)
                .frame(width: 48, alignment: .trailing)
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
