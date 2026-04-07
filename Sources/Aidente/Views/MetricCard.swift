import SwiftUI

/// Reusable card component for dashboard metrics.
struct MetricCard<Content: View>: View {
    let title: String
    let icon: Image
    let iconColor: Color
    @ViewBuilder let content: () -> Content

    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(iconColor.opacity(isHovering ? 0.22 : 0.14))
                    icon
                        .scaledFont(.subheadline, weight: .semibold)
                        .foregroundStyle(iconColor)
                }
                .frame(width: 28, height: 28)

                Text(title)
                    .scaledFont(.headline, weight: .medium)
                    .foregroundStyle(.primary.opacity(0.72))

                Spacer(minLength: 0)

                Circle()
                    .fill(iconColor.opacity(isHovering ? 0.95 : 0.7))
                    .frame(width: 6, height: 6)
                    .shadow(color: iconColor.opacity(isHovering ? 0.5 : 0.2), radius: 8)
            }

            content()
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    iconColor.opacity(isHovering ? 0.1 : 0.06),
                                    .white.opacity(0.02),
                                    .clear
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.22),
                            iconColor.opacity(0.16),
                            .white.opacity(0.08)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: .black.opacity(isHovering ? 0.12 : 0.06), radius: isHovering ? 20 : 12, x: 0, y: isHovering ? 14 : 6)
        .shadow(color: iconColor.opacity(isHovering ? 0.14 : 0.06), radius: isHovering ? 26 : 18, x: 0, y: 0)
        .scaleEffect(isHovering ? 1.01 : 1)
        .offset(y: isHovering ? -2 : 0)
        .animation(.snappy(duration: 0.28, extraBounce: 0), value: isHovering)
        .onHover { hovering in
            isHovering = hovering
        }
    }
}
