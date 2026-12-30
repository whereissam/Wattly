import SwiftUI
import WidgetKit
import BatteryKit
import WattlyKit

struct BatterySpecsWidgetView: View {
    let entry: BatteryEntry
    let family: WidgetFamily

    var body: some View {
        if family == .systemMedium {
            HStack(spacing: 12) {
                column(large: true)
                WidgetPanel(label: "BATTERY") {
                    VStack(spacing: 6) {
                        if let s = entry.status {
                            specRow("Design capacity", "\(s.designCapacity.formatted()) mAh")
                            specRow("Cycles", "\(s.cycleCount)")
                            if let mfg = s.manufactureDate {
                                specRow("Manufactured", mfg.formatted(date: .abbreviated, time: .omitted))
                            }
                        }
                        if let age = entry.sharedState?.batteryAge {
                            specRow("Battery Age", age)
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .center)
                }
            }
        } else {
            column(large: false)
        }
    }

    private func column(large: Bool) -> some View {
        WidgetValueColumn(
            icon: "cpu", title: "Battery Specs", tint: .purple,
            value: entry.hardwareInfo?.chipFamily.rawValue ?? String(localized: "Unknown"),
            caption: entry.hardwareInfo?.modelIdentifier,
            detail: entry.sharedState?.batteryAge.map { String(localized: "Battery age \($0)") },
            large: large)
    }

    private func specRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(widgetL(label)).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.system(size: 11, weight: .medium))
        .lineLimit(1)
    }
}
