import SwiftUI
import WidgetKit
import BatteryKit
import WattlyKit

struct BatterySpecsWidgetView: View {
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
        VStack(alignment: .leading, spacing: 5) {
            Label("Specs", systemImage: "cpu")
                .font(.caption2)
                .foregroundStyle(.purple)

            specRow("Model", entry.hardwareInfo?.modelIdentifier ?? String(localized: "Unknown"))
            specRow("Chip", entry.hardwareInfo?.chipFamily.rawValue ?? String(localized: "Unknown"))
            if let age = entry.sharedState?.batteryAge {
                specRow("Age", age)
            }
        }
    }

    private var mediumLayout: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Battery Specs", systemImage: "cpu")
                .font(.caption)
                .foregroundStyle(.purple)

            specRow("Model", entry.hardwareInfo?.modelIdentifier ?? String(localized: "Unknown"))
            specRow("Chip", entry.hardwareInfo?.chipFamily.rawValue ?? String(localized: "Unknown"))
            if let mfg = entry.status?.manufactureDate {
                specRow("Manufactured", mfg.formatted(date: .abbreviated, time: .omitted))
            }
            if let age = entry.sharedState?.batteryAge {
                specRow("Battery Age", age)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private func specRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(widgetL(label))
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption2)
                .fontWeight(.medium)
        }
    }
}
