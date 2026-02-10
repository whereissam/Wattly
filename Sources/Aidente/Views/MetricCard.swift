import SwiftUI

/// Reusable card component for dashboard metrics.
struct MetricCard<Content: View>: View {
    let title: String
    let icon: Image
    let iconColor: Color
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                icon
                    .scaledFont(.subheadline)
                    .foregroundStyle(iconColor)
                Text(title)
                    .scaledFont(.headline, weight: .medium)
                    .foregroundStyle(.secondary)
            }
            content()
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(.secondary.opacity(0.2), lineWidth: 1))
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 2)
    }
}
