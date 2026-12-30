import SwiftUI

/// Menu bar display settings — AlDente-style vertical list layout.
struct MenuBarSettingsView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                iconStyleSection
                Divider()
                displaySection
                Divider()
                layoutSection
            }
            .padding(24)
        }
        .navigationTitle("Menu Bar")
    }

    // MARK: - Icon Style

    private var iconStyleSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(Image(systemName: "paintpalette"), "Icon Style")

            // Wraps onto a second row when the page is narrow or the text size
            // is large, instead of pushing the last card past the edge.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 10)], spacing: 10) {
                ForEach(MenuBarIconStyle.allCases) { style in
                    iconStyleCell(style)
                }
            }

            Text(localized: viewModel.resolvedIconStyle.summary)
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Each cell previews the real icon at the current charge level and limit.
    private func iconStyleCell(_ style: MenuBarIconStyle) -> some View {
        let isSelected = viewModel.resolvedIconStyle == style
        let percent = viewModel.batteryStatus?.currentPercent ?? 80
        let limit = viewModel.chargeControlEnabled ? viewModel.chargeLimitPercent : 80
        return VStack(spacing: 8) {
            Group {
                if let glyph = MenuBarGlyph.image(style: style, percent: percent, limit: limit,
                                                  isCharging: false, heatActive: false, scale: 1.4) {
                    Image(nsImage: glyph).renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                }
            }
            .foregroundStyle(isSelected ? Brand.greenBright : .primary)
            .frame(maxWidth: 64)
            .frame(height: 26)
            Text(localized: style.rawValue)
                .scaledFont(size: 10, weight: .medium)
                .foregroundStyle(isSelected ? .primary : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? Brand.accent.opacity(0.14) : Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? Brand.accent.opacity(0.8) : Color.primary.opacity(0.1),
                              lineWidth: isSelected ? 1.5 : 1)
        )
        .onTapGesture {
            viewModel.menuBarIconStyle = style.rawValue
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(localized: style.rawValue))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: - Display

    private var displaySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(Image(systemName: "eye"), "Display")

            GroupedCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionToggleRow(Image(systemName: "number"), "Show Battery Percentage",
                                     isOn: $viewModel.showPercentInMenuBar)

                    Divider()

                    SectionToggleRow(Image(systemName: "bolt"), "Show Power (Watts)",
                                     isOn: $viewModel.showWattsInMenuBar)

                    Divider()

                    SectionToggleRow(Image(systemName: "waveform.path.ecg"), "Battery Trend Sparkline",
                                     tooltip: "Shows a tiny line chart of recent battery level in the menu bar.",
                                     isOn: $viewModel.showMenuBarSparkline)

                    Divider()

                    SectionToggleRow(Image(systemName: "cpu"), "Hardware Battery Percentage",
                                     tooltip: "Shows raw battery percentage from hardware alongside macOS-smoothed value.",
                                     isOn: $viewModel.showHardwarePercent)

                    Divider()

                    SectionToggleRow(Image(systemName: "chart.bar"), "Power Flow Diagram",
                                     tooltip: "Animated diagram of power flowing between AC, system, and battery in the popover.",
                                     isOn: $viewModel.showPowerFlow)

                    Divider()

                    SectionRow(Image(systemName: "clock"), "Update Interval") {
                        PillSegmentedPicker(
                            selection: $viewModel.menuBarUpdateInterval,
                            options: [1.0, 5.0, 15.0, 30.0],
                            label: { "\(Int($0))s" }
                        )
                    }
                }
            }
        }
    }

    // MARK: - Layout

    private var layoutSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(Image(systemName: "ruler"), "Layout")

            GroupedCard {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Item Spacing")
                            .scaledFont(.caption, weight: .medium)
                        Spacer()
                    }

                    StyledSlider(value: $viewModel.menuBarItemSpacing, range: 0...20, step: 1, tint: .indigo, suffix: "pt")

                    // Live preview
                    HStack {
                        Spacer()
                        menuBarPreview
                        Spacer()
                    }
                    .padding(.top, 4)
                }
            }
        }
    }

    private var menuBarPreview: some View {
        let percent = viewModel.batteryStatus?.currentPercent ?? 75
        let style = viewModel.resolvedIconStyle

        return HStack(spacing: viewModel.menuBarItemSpacing) {
            if let glyph = MenuBarGlyph.image(
                style: style, percent: percent,
                limit: viewModel.chargeControlEnabled ? viewModel.chargeLimitPercent : nil,
                isCharging: viewModel.batteryStatus?.isCharging ?? false, heatActive: false) {
                Image(nsImage: glyph).renderingMode(.template)
            }

            if viewModel.showPercentInMenuBar {
                Text("\(percent)%")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
            }

            if viewModel.showWattsInMenuBar {
                Text("12W")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.07), in: Capsule())
    }
}
