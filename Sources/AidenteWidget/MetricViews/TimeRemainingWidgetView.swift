import SwiftUI
import WidgetKit
import BatteryKit

struct TimeRemainingWidgetView: View {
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
            Image(systemName: "clock.fill")
                .font(.title2)
                .foregroundStyle(.indigo)

            if let ttf = entry.status?.timeToFull, ttf > 0 {
                Text(formatMinutes(ttf))
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                Text("until full")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else if let tte = entry.status?.timeToEmpty, tte > 0 {
                Text(formatMinutes(tte))
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                Text("until empty")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("--")
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(statusLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var mediumLayout: some View {
        HStack(spacing: 16) {
            Image(systemName: "clock.fill")
                .font(.largeTitle)
                .foregroundStyle(.indigo)

            VStack(alignment: .leading, spacing: 6) {
                Text("Time Remaining")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let ttf = entry.status?.timeToFull, ttf > 0 {
                    Text(formatMinutes(ttf))
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                    Text("until full")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else if let tte = entry.status?.timeToEmpty, tte > 0 {
                    Text(formatMinutes(tte))
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                    Text("until empty")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    Text("--")
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(statusLabel)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
    }

    private var statusLabel: String {
        entry.status?.isACConnected == true ? "Fully charged" : "Calculating..."
    }

    private func formatMinutes(_ minutes: Int) -> String {
        let h = minutes / 60
        let m = minutes % 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m) min"
    }
}
