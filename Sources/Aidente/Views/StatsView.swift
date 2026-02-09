import SwiftUI

/// Battery stats detail view.
struct StatsView: View {
    @ObservedObject var viewModel: AppViewModel

    @State private var showElectrical: Bool

    init(viewModel: AppViewModel) {
        self._viewModel = ObservedObject(wrappedValue: viewModel)
        // Default to expanded when AC is connected
        self._showElectrical = State(initialValue: viewModel.batteryStatus?.isACConnected == true)
    }

    var body: some View {
        VStack(spacing: 12) {
            // Health
            statRow(
                icon: "heart.fill",
                label: "Health",
                value: viewModel.batteryStatus.map {
                    String(format: "%.1f%%", $0.healthPercent)
                } ?? "—",
                detail: viewModel.batteryStatus.map {
                    "\($0.maxCapacity) / \($0.designCapacity) mAh"
                }
            )

            // Cycle count
            statRow(
                icon: "arrow.triangle.2.circlepath",
                label: "Cycle Count",
                value: viewModel.batteryStatus.map { "\($0.cycleCount)" } ?? "—",
                detail: "of ~1000 recommended"
            )

            // Temperature
            if let temp = viewModel.batteryStatus?.temperature, temp > 0 {
                statRow(
                    icon: "thermometer.medium",
                    label: "Temperature",
                    value: String(format: "%.1f°C", temp),
                    color: temperatureColor(temp)
                )
            }

            // Electrical detail (collapsible)
            DisclosureGroup(isExpanded: $showElectrical) {
                VStack(spacing: 8) {
                    if let status = viewModel.batteryStatus {
                        statRow(
                            icon: "bolt.fill",
                            label: "Voltage",
                            value: String(format: "%.3f V", status.voltage)
                        )
                        statRow(
                            icon: "arrow.down.to.line",
                            label: "Current",
                            value: String(format: "%.0f mA", status.amperage)
                        )
                        let watts = status.voltage * abs(status.amperage) / 1000.0
                        statRow(
                            icon: "bolt.circle",
                            label: "Power",
                            value: String(format: "%.1f W", watts)
                        )
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Electrical")
                        .font(.subheadline)
                }
            }

            // Time estimates
            if let ttf = viewModel.batteryStatus?.timeToFull, ttf > 0 {
                statRow(
                    icon: "clock.fill",
                    label: "Time to Full",
                    value: formatMinutes(ttf)
                )
            }
            if let tte = viewModel.batteryStatus?.timeToEmpty, tte > 0 {
                statRow(
                    icon: "clock",
                    label: "Time Remaining",
                    value: formatMinutes(tte)
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - Row

    private func statRow(
        icon: String, label: String, value: String,
        detail: String? = nil, color: Color? = nil
    ) -> some View {
        HStack {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(color ?? .secondary)
                .frame(width: 16)

            Text(label)
                .font(.subheadline)

            Spacer()

            VStack(alignment: .trailing, spacing: 1) {
                Text(value)
                    .font(.subheadline.monospacedDigit().weight(.medium))
                    .foregroundStyle(color ?? .primary)

                if let detail {
                    Text(detail)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    // MARK: - Helpers

    private func temperatureColor(_ temp: Double) -> Color {
        switch temp {
        case ..<35: return .green
        case ..<40: return .yellow
        default: return .red
        }
    }

    private func formatMinutes(_ minutes: Int) -> String {
        let h = minutes / 60
        let m = minutes % 60
        if h > 0 {
            return "\(h)h \(m)m"
        }
        return "\(m) min"
    }
}
