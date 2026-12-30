import SwiftUI

/// Reusable card component for dashboard metrics.
struct MetricCard<Content: View>: View {
    let title: String
    let icon: Image
    let iconColor: Color
    var fillsHeight: Bool = false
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
        // Stretch inside the card background, so a row of cards given the
        // same height all draw the same height (the frame used to sit
        // outside the background and only padded the gap).
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
        .glassCard(.standard)
        .accessibilityElement(children: .contain)
    }
}
