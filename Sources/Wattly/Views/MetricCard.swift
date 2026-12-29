import SwiftUI

/// Reusable card component for dashboard metrics.
struct MetricCard<Content: View>: View {
    let title: String
    let icon: Image
    let iconColor: Color
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                // Neutral glyph: per-card colors made the grid look like a rainbow.
                // `iconColor` is kept in the API for call-site compatibility.
                icon
                    .scaledFont(.subheadline, weight: .medium)
                    .foregroundStyle(.secondary)
                    .frame(width: 18)

                Text(localized: title)
                    .scaledFont(.subheadline, weight: .semibold)
                    .foregroundStyle(.secondary)

                Spacer(minLength: 0)
            }

            content()
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .glassCard(.standard)
        .accessibilityElement(children: .contain)
    }
}
