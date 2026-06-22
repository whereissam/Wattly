import SwiftUI
import WidgetKit
import BatteryKit

struct TemperatureWidgetView: View {
    let entry: BatteryEntry
    let family: WidgetFamily

    var body: some View {
        switch family {
        case .systemMedium:
            mediumLayout
        default:
            smallLayout
        }
    }

    private var smallLayout: some View {
        VStack(spacing: 6) {
            Image(systemName: "thermometer.medium")
                .font(.title2)
                .foregroundStyle(tempColor)

            if let temp = entry.status?.temperature, temp > 0 {
                Text(String(format: "%.1f\u{00B0}C", temp))
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .monospacedDigit()

                Text(WidgetColors.temperatureLabel(temp))
                    .font(.caption)
                    .foregroundStyle(tempColor)
            } else {
                Text("--\u{00B0}C")
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var mediumLayout: some View {
        HStack(spacing: 16) {
            Image(systemName: "thermometer.medium")
                .font(.largeTitle)
                .foregroundStyle(tempColor)

            VStack(alignment: .leading, spacing: 6) {
                WidgetSectionHeader(icon: "thermometer.medium", title: "Temperature", iconColor: tempColor)

                if let temp = entry.status?.temperature, temp > 0 {
                    Text(String(format: "%.1f\u{00B0}C", temp))
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .monospacedDigit()

                    Text(WidgetColors.temperatureLabel(temp))
                        .font(.callout)
                        .foregroundStyle(tempColor)
                } else {
                    Text("--\u{00B0}C")
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
    }

    private var tempColor: Color {
        guard let temp = entry.status?.temperature else { return .secondary }
        return WidgetColors.temperature(temp)
    }
}
