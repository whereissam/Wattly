import SwiftUI
import WidgetKit
import WattlyKit

struct CalibrationWidgetView: View {
    let entry: BatteryEntry
    let family: WidgetFamily

    var body: some View {
        if family == .systemMedium {
            HStack(spacing: 12) {
                column(large: true)
                WidgetPanel(label: "ADVICE") {
                    Text(advice)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        } else {
            column(large: false)
        }
    }

    private var date: Date? { entry.sharedState?.lastCalibrationDate }

    private func column(large: Bool) -> some View {
        WidgetValueColumn(
            icon: date == nil ? "clock.badge.questionmark" : "checkmark.seal.fill",
            title: "Last Calibration", tint: calibrationColor,
            value: date.map { String(localized: "\(daysAgo($0)) days ago") } ?? String(localized: "Never"),
            valueColor: date == nil ? .secondary : .primary,
            caption: date?.formatted(date: .abbreviated, time: .omitted) ?? String(localized: "No calibration recorded"),
            captionColor: .secondary,
            large: large)
    }

    private var advice: String {
        guard let date else { return String(localized: "Calibrating every few months keeps the percentage accurate.") }
        return daysAgo(date) > 90
            ? String(localized: "It has been over 90 days. Consider recalibrating.")
            : String(localized: "The percentage reading is up to date.")
    }

    private var calibrationColor: Color {
        guard let date = entry.sharedState?.lastCalibrationDate else { return .secondary }
        return daysAgo(date) > 90 ? .yellow : .green
    }

    private func daysAgo(_ date: Date) -> Int {
        Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
    }
}
