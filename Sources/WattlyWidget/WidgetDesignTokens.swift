import SwiftUI
import WidgetKit
import BatteryKit

// MARK: - Widget Color Helpers

enum WidgetColors {
    static func batteryLevel(_ percent: Int) -> Color {
        switch percent {
        case ...20: return .red
        case ...40: return .orange
        default: return .green
        }
    }

    static func health(_ percent: Double) -> Color {
        switch percent {
        case ..<70: return .red
        case ..<85: return .yellow
        default: return .green
        }
    }

    static func temperature(_ temp: Double) -> Color {
        switch temp {
        case ..<35: return .green
        case ..<40: return .yellow
        default: return .red
        }
    }

    static func temperatureLabel(_ temp: Double) -> String {
        switch temp {
        case ..<35: return String(localized: "Normal")
        case ..<40: return String(localized: "Warm")
        default: return String(localized: "Hot")
        }
    }

    static func chargingIcon(_ status: BatteryStatus) -> String {
        if status.isCharging { return "bolt.fill" }
        if status.isACConnected { return "powerplug.fill" }
        return "battery.100percent"
    }

    static func statusDot(_ status: BatteryStatus) -> Color {
        if status.isCharging { return .green }
        if status.isACConnected { return .yellow }
        return .secondary
    }

    static func statusLabel(_ status: BatteryStatus) -> String {
        if status.isCharging { return String(localized: "Charging") }
        if status.isACConnected { return String(localized: "On AC") }
        return String(localized: "Battery")
    }
}

/// Looks a runtime string up in the widget's string catalog.
func widgetL(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: nil)
}

// MARK: - Widget Format Helpers

enum WidgetFormat {
    static func minutes(_ minutes: Int) -> String {
        let h = minutes / 60
        let m = minutes % 60
        if h > 0 { return String(localized: "\(h)h \(m)m") }
        return String(localized: "\(m) min")
    }
}

// MARK: - Widget Container Background

/// Subtle gradient container background that adds depth to widgets.
struct WidgetGradientBackground: View {
    var tint: Color? = nil
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ContainerRelativeShape()
            .fill(
                LinearGradient(
                    // Follows the system appearance; a fixed dark fill left
                    // the (black) light-mode text unreadable.
                    colors: scheme == .dark
                        ? [Color(white: 0.12), Color(white: 0.08)]
                        : [Color(white: 1.0), Color(white: 0.94)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(alignment: .topLeading) {
                if let tint {
                    Circle()
                        .fill(tint.opacity(0.08))
                        .frame(width: 120, height: 120)
                        .blur(radius: 40)
                        .offset(x: -30, y: -30)
                }
            }
    }
}

// MARK: - Widget Section Header

struct WidgetSectionHeader: View {
    let icon: String
    let title: String
    var iconColor: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(iconColor.opacity(0.7))
            Text(widgetL(title).uppercased())
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(0.4)
        }
    }
}

// MARK: - Widget Ring Gauge

struct WidgetRingGauge: View {
    let percent: Int
    let color: Color
    var lineWidth: CGFloat = 5
    var icon: String? = nil
    var showUnit: Bool = true
    /// Override digit font size. If nil, auto-sizes based on lineWidth.
    var fontSize: CGFloat? = nil

    private var clampedPercent: Double {
        min(max(Double(percent), 0), 100)
    }

    private var digitSize: CGFloat {
        fontSize ?? (lineWidth < 5 ? 14 : 26)
    }

    private var smallSize: CGFloat {
        fontSize.map { $0 * 0.38 } ?? (lineWidth < 5 ? 8 : 10)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.12), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: clampedPercent / 100.0)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))

            VStack(spacing: 0) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: smallSize, weight: .semibold))
                        .foregroundStyle(color.opacity(0.7))
                }
                Text("\(percent)")
                    .font(.system(size: digitSize, weight: .bold, design: .rounded))
                    .monospacedDigit()
                if showUnit {
                    Text("%")
                        .font(.system(size: smallSize, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Widget Delta Tag

struct WidgetDeltaTag: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
    }
}

// MARK: - Widget No Data View

struct WidgetNoDataView: View {
    var icon: String = "battery.0percent"

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 28))
                .foregroundStyle(.quaternary)
            Text("No Data")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
