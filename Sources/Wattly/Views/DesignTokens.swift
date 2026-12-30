import SwiftUI
import WattlyKit

// MARK: - Brand

/// Wattly's look, taken from the app icon: graphite surfaces and one accent,
/// the icon's battery green. No other hue is used for decoration; red/orange
/// are reserved for warnings.
enum Brand {
    /// Battery green (icon fill, bottom stop).
    static let green = Color(red: 0x2F / 255, green: 0xBF / 255, blue: 0x5B / 255)
    /// Battery green (icon fill, top stop).
    static let greenBright = Color(red: 0x5B / 255, green: 0xE0 / 255, blue: 0x7E / 255)
    /// The single accent colour for selection, switches and progress.
    static let accent = green
    /// Vertical fill used for switches and the battery bar, like the icon's cell.
    static let accentFill = LinearGradient(colors: [greenBright, green], startPoint: .top, endPoint: .bottom)

    /// Graphite, from the icon background.
    static let canvasDark = Color(red: 0x15 / 255, green: 0x18 / 255, blue: 0x1D / 255)
    static let cardTopDark = Color(red: 0x27 / 255, green: 0x2C / 255, blue: 0x34 / 255)
    static let cardBottomDark = Color(red: 0x1D / 255, green: 0x21 / 255, blue: 0x27 / 255)
}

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

    /// Dark mode: a graphite gradient like the app icon's background.
    private var fill: AnyShapeStyle {
        if colorScheme == .dark {
            let opacity: Double = style == .subtle ? 0.75 : 1
            return AnyShapeStyle(LinearGradient(
                colors: [Brand.cardTopDark.opacity(opacity), Brand.cardBottomDark.opacity(opacity)],
                startPoint: .top, endPoint: .bottom))
        }
        switch style {
        case .prominent, .standard: return AnyShapeStyle(Color.white.opacity(0.85))
        case .subtle: return AnyShapeStyle(Color.black.opacity(0.03))
        }
    }

    /// A lit top edge fading out toward the bottom, instead of a flat grey outline.
    private var border: AnyShapeStyle {
        if colorScheme == .dark {
            return AnyShapeStyle(LinearGradient(
                colors: [.white.opacity(0.13), .white.opacity(0.03)],
                startPoint: .top, endPoint: .bottom))
        }
        return AnyShapeStyle(Color.black.opacity(0.07))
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

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        colorScheme == .dark ? Brand.canvasDark : Color(nsColor: .windowBackgroundColor)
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
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .layoutPriority(1)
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



// MARK: - Progress bar

/// Brand capsule bar in place of the stock linear ProgressView.
/// `tint` nil = the green brand gradient.
struct BrandProgressBar: View {
    let value: Double          // 0...1
    var tint: Color? = nil
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(Brand.accentFill))
                    .frame(width: max(height, proxy.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityValue("\(Int((min(max(value, 0), 1) * 100).rounded()))%")
    }
}
