import SwiftUI
import WattlyKit

// MARK: - Glass Card Modifier

/// Unified card background used across Dashboard, ChargeControl, Insights, and Settings.
/// Replaces MetricCard's background, controlCard, chartCard, and GroupedCard styles.
enum GlassCardStyle {
    /// Hero sections, overview cards — larger radius, heavier shadow
    case prominent
    /// Standard metric/content cards — default radius, moderate shadow
    case standard
    /// Settings grouped items — smaller radius, minimal shadow
    case subtle
}

struct GlassCardModifier: ViewModifier {
    let style: GlassCardStyle
    /// Kept for API compatibility. Cards are intentionally neutral now: colored
    /// washes and glows on every card made the UI look muddy, so color is
    /// reserved for icons, values and status.
    var tint: Color = .clear

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(border, lineWidth: 1))
            .shadow(color: .black.opacity(shadowOpacity), radius: 8, x: 0, y: 2)
    }

    private var cornerRadius: CGFloat {
        switch style {
        case .prominent: return 18
        case .standard: return 14
        case .subtle: return 10
        }
    }

    private var padding: CGFloat {
        switch style {
        case .prominent: return 22
        case .standard: return 16
        case .subtle: return 14
        }
    }

    private var fill: Color {
        let dark = colorScheme == .dark
        switch style {
        case .prominent, .standard: return dark ? .white.opacity(0.055) : .white.opacity(0.85)
        case .subtle: return dark ? .white.opacity(0.035) : .black.opacity(0.03)
        }
    }

    private var border: Color {
        colorScheme == .dark ? .white.opacity(0.08) : .black.opacity(0.07)
    }

    private var shadowOpacity: Double {
        switch style {
        case .prominent, .standard: return colorScheme == .dark ? 0 : 0.05
        case .subtle: return 0
        }
    }
}

extension View {
    func glassCard(_ style: GlassCardStyle = .standard, tint: Color = .clear) -> some View {
        modifier(GlassCardModifier(style: style, tint: tint))
    }
}

// MARK: - Conditional Modifier Helper

extension View {
    @ViewBuilder
    func `if`<Transform: View>(_ condition: Bool, transform: (Self) -> Transform) -> some View {
        if condition {
            transform(self)
        } else {
            self
        }
    }
}

// MARK: - Page Background

/// Reusable gradient background with subtle accent blobs.
/// Replaces dashboardBackground, chargeControlBackground, etc.
struct PageBackground: View {
    /// Kept for API compatibility; the page background is now the plain window
    /// background (the tinted blobs read as a muddy green/blue cast).
    var primary: Color = .blue
    var secondary: Color = .green

    var body: some View {
        Color(nsColor: .windowBackgroundColor)
    }
}

// MARK: - Card Header

/// Reusable card header with icon badge + title + subtitle.
struct CardHeader: View {
    let icon: Image
    let title: String
    var subtitle: String? = nil
    var iconColor: Color = .secondary
    var iconSize: CGFloat = 34

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            icon
                .scaledFont(.title3, weight: .regular)
                .foregroundStyle(.secondary)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                Text(localized: title)
                    .scaledFont(.headline, weight: .medium)
                    .foregroundStyle(.primary.opacity(0.8))
                if let subtitle {
                    Text(localized: subtitle)
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Status Indicator Dot

struct StatusDot: View {
    let color: Color
    var size: CGFloat = 7

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
    }
}

// MARK: - Shared Color Helpers

enum BatteryColors {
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
        case ..<35: return "Normal"
        case ..<40: return "Warm"
        default: return "Hot"
        }
    }

    static func batteryLevel(_ percent: Int) -> Color {
        switch percent {
        case ...20: return .red
        case ...40: return .orange
        default: return .green
        }
    }

    static func stress(_ level: StressLevel) -> Color {
        switch level {
        case .low: return .green
        case .medium: return .yellow
        case .high: return .red
        }
    }
}

// MARK: - Shared Format Helpers

enum BatteryFormat {
    static func minutes(_ minutes: Int) -> String {
        let h = minutes / 60
        let m = minutes % 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m) min"
    }
}

