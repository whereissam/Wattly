import SwiftUI
import WidgetKit
import BatteryKit
import WattlyKit

struct PowerAdapterWidgetView: View {
    let entry: BatteryEntry
    let family: WidgetFamily

    private var status: BatteryStatus? { entry.status }
    private var connected: Bool { status?.isACConnected == true }

    var body: some View {
        if family == .systemMedium {
            HStack(spacing: 12) {
                column(large: true)
                WidgetPanel(label: connected ? "ADAPTER" : "BATTERY") {
                    if connected { adapterDetails } else { batteryDetails }
                }
            }
        } else {
            column(large: false)
        }
    }

    private func column(large: Bool) -> some View {
        WidgetValueColumn(
            icon: "powerplug.fill", title: "Power Adapter", tint: connected ? .green : .secondary,
            value: connected ? (status?.adapterWatts.map { String(format: "%.0f", $0) } ?? "--") : String(localized: "Not Connected"),
            unit: connected ? "W" : nil,
            valueColor: connected ? .primary : .secondary,
            caption: connected ? status?.adapterName : String(localized: "Running on battery"),
            large: large)
    }

    private var adapterDetails: some View {
        VStack(spacing: 6) {
            if let v = status?.adapterVoltage { row("Voltage", String(format: "%.1f V", v)) }
            if let a = status?.adapterAmperage { row("Current", String(format: "%.2f A", a)) }
            if let s = status { row("Battery", "\(s.currentPercent)%") }
        }
        .frame(maxHeight: .infinity, alignment: .center)
    }

    private var batteryDetails: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let s = status {
                Text("\(s.currentPercent)%")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                WidgetLimitBar(percent: s.currentPercent, limit: nil, height: 6)
                if let tte = s.timeToEmpty, tte > 0 {
                    Text(String(localized: "\(WidgetFormat.minutes(tte)) remaining"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(widgetL(label)).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.system(size: 11, weight: .medium))
    }
}
