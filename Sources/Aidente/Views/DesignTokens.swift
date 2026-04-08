import SwiftUI
import AidenteKit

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
    var tint: Color = .clear
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(backgroundFill)
            .overlay(borderOverlay)
            .shadow(color: shadowColor, radius: shadowRadius, x: 0, y: shadowY)
            .if(style != .subtle) { view in
                view
                    .shadow(color: tintShadow, radius: tintShadowRadius, x: 0, y: 0)
                    .scaleEffect(isHovering ? 1.008 : 1)
                    .offset(y: isHovering ? -1 : 0)
                    .animation(.snappy(duration: 0.28, extraBounce: 0), value: isHovering)
                    .onHover { isHovering = $0 }
            }
    }

    private var cornerRadius: CGFloat {
        switch style {
        case .prominent: return 28
        case .standard: return 22
        case .subtle: return 12
        }
    }

    private var padding: CGFloat {
        switch style {
        case .prominent: return 24
        case .standard: return 20
        case .subtle: return 16
        }
    }

    @ViewBuilder
    private var backgroundFill: some View {
        switch style {
        case .prominent:
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    tint.opacity(isHovering ? 0.12 : 0.08),
                                    .white.opacity(0.02),
                                    .clear
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
        case .standard:
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    tint.opacity(isHovering ? 0.1 : 0.06),
                                    .white.opacity(0.02),
                                    .clear
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
        case .subtle:
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.ultraThinMaterial.opacity(0.5))
        }
    }

    @ViewBuilder
    private var borderOverlay: some View {
        switch style {
        case .prominent, .standard:
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            .white.opacity(isHovering ? 0.28 : 0.2),
                            tint.opacity(0.14),
                            .white.opacity(0.06)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        case .subtle:
            EmptyView()
        }
    }

    private var shadowColor: Color {
        switch style {
        case .prominent: return .black.opacity(isHovering ? 0.14 : 0.08)
        case .standard: return .black.opacity(isHovering ? 0.1 : 0.06)
        case .subtle: return .clear
        }
    }

    private var shadowRadius: CGFloat {
        switch style {
        case .prominent: return isHovering ? 24 : 16
        case .standard: return isHovering ? 18 : 10
        case .subtle: return 0
        }
    }

    private var shadowY: CGFloat {
        switch style {
        case .prominent: return isHovering ? 14 : 8
        case .standard: return isHovering ? 10 : 5
        case .subtle: return 0
        }
    }

    private var tintShadow: Color {
        switch style {
        case .prominent: return tint.opacity(isHovering ? 0.16 : 0.08)
        case .standard: return tint.opacity(isHovering ? 0.12 : 0.06)
        case .subtle: return .clear
        }
    }

    private var tintShadowRadius: CGFloat {
        switch style {
        case .prominent: return isHovering ? 28 : 20
        case .standard: return isHovering ? 22 : 14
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
    var primary: Color = .blue
    var secondary: Color = .green

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)

            LinearGradient(
                colors: [
                    primary.opacity(0.07),
                    .clear,
                    secondary.opacity(0.05)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(primary.opacity(0.06))
                .frame(width: 400, height: 400)
                .blur(radius: 120)
                .offset(x: -260, y: -160)

            Circle()
                .fill(secondary.opacity(0.04))
                .frame(width: 340, height: 340)
                .blur(radius: 100)
                .offset(x: 320, y: -100)
        }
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
            ZStack {
                RoundedRectangle(cornerRadius: iconSize > 30 ? 12 : 10, style: .continuous)
                    .fill(iconColor.opacity(0.12))
                icon
                    .scaledFont(iconSize > 30 ? .subheadline : .caption, weight: .semibold)
                    .foregroundStyle(iconColor)
            }
            .frame(width: iconSize, height: iconSize)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .scaledFont(.headline, weight: .medium)
                    .foregroundStyle(.primary.opacity(0.8))
                if let subtitle {
                    Text(subtitle)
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
            .shadow(color: color.opacity(0.35), radius: 6)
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

