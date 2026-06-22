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
        .glassCard(.standard, tint: iconColor)
        .onHover { isHovering = $0 }
    }
}
