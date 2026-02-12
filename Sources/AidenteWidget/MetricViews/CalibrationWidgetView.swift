import SwiftUI
import WidgetKit
import AidenteKit

struct CalibrationWidgetView: View {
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
            Image(systemName: "checkmark.seal.fill")
                .font(.title2)
                .foregroundStyle(calibrationColor)

            if let date = entry.sharedState?.lastCalibrationDate {
                Text(date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption)
                    .fontWeight(.medium)

                let days = daysAgo(date)
                Text("\(days)d ago")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if days > 90 {
                    Label("Recalibrate", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.yellow)
                }
            } else {
                Text("Never")
                    .font(.system(.callout, design: .rounded, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var mediumLayout: some View {
        HStack(spacing: 16) {
            Image(systemName: "checkmark.seal.fill")
                .font(.largeTitle)
                .foregroundStyle(calibrationColor)

            VStack(alignment: .leading, spacing: 6) {
                Text("Last Calibration")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let date = entry.sharedState?.lastCalibrationDate {
                    Text(date.formatted(date: .abbreviated, time: .omitted))
                        .font(.system(.title3, design: .rounded, weight: .medium))

                    let days = daysAgo(date)
                    Text("\(days) days ago")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if days > 90 {
                        Label("Consider recalibrating", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(.yellow)
                    }
                } else {
                    Text("Never")
                        .font(.system(.title3, design: .rounded, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("No calibration recorded")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
    }

    private var calibrationColor: Color {
        guard let date = entry.sharedState?.lastCalibrationDate else { return .secondary }
        return daysAgo(date) > 90 ? .yellow : .green
    }

    private func daysAgo(_ date: Date) -> Int {
        Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
    }
}
