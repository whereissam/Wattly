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

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                ForEach(MenuBarIconStyle.allCases) { style in
                    iconStyleCell(style)
                }
            }
        }
    }

    private func iconStyleCell(_ style: MenuBarIconStyle) -> some View {
        let isSelected = viewModel.resolvedIconStyle == style
        return VStack(spacing: 6) {
            Image(systemName: style.previewIcon)
                .font(.system(size: 20))
                .frame(height: 24)
            Text(localized: style.rawValue)
                .scaledFont(size: 9, weight: .medium)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: isSelected ? 2 : 1)
        )
        .onTapGesture {
            viewModel.menuBarIconStyle = style.rawValue
        }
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
            Image(systemName: style.previewIcon)
                .font(.system(size: 14))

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
        .background(.quaternary, in: Capsule())
    }
}
