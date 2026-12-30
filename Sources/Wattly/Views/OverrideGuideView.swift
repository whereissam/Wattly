import SwiftUI
import WattlyKit

/// Actionable guide shown when charge control confidence is degraded.
/// Lists detected causes with fix instructions and deep links.
struct OverrideGuideView: View {
    let causes: [OverrideCause]
    let episode: OverrideEpisode?
    var onCheckAgain: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                Text("macOS is overriding charge control")
                    .scaledFont(.caption, weight: .semibold)
                    .foregroundStyle(.yellow)
            }

            // Duration
            if let episode {
                Text("Override active for \(episode.durationDescription)")
                    .scaledFont(size: 10)
                    .foregroundStyle(.tertiary)
            }

            // Causes with fix instructions
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(causes.enumerated()), id: \.offset) { _, cause in
                    causeRow(cause)
                }
            }

            // Actions
            HStack(spacing: 8) {
                Button {
                    onCheckAgain()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.clockwise")
                            .scaledFont(size: 9)
                        Text("Check Again")
                            .scaledFont(size: 10, weight: .medium)
                    }
                }
                .buttonStyle(.capsuleSmall)

                if causes.contains(where: { if case .optimizedChargingEnabled = $0 { return true }; return false }) {
                    Button {
                        openBatterySettings()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "gear")
                                .scaledFont(size: 9)
                            Text("Battery Settings")
                                .scaledFont(size: 10, weight: .medium)
                        }
                    }
                    .buttonStyle(.capsuleSmall)
                    .foregroundStyle(Brand.accent)
                }
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.yellow.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func causeRow(_ cause: OverrideCause) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: cause.iconName)
                .scaledFont(size: 10)
                .foregroundStyle(causeColor(cause))
                .frame(width: 14)

            VStack(alignment: .leading, spacing: 1) {
                Text(localized: cause.title)
                    .scaledFont(size: 11, weight: .medium)
                Text(localized: cause.fixInstruction)
                    .scaledFont(size: 10)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func causeColor(_ cause: OverrideCause) -> Color {
        switch cause.colorName {
        case "blue": return Brand.accent
        case "purple": return .purple
        case "red": return .red
        case "orange": return .orange
        default: return .yellow
        }
    }

    private func openBatterySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
