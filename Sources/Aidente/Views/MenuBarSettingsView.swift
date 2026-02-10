import SwiftUI

/// Menu bar display settings: icon style, spacing, percent, watts, hardware %, power flow, update interval.
struct MenuBarSettingsView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Form {
                    iconStyleSection
                    layoutSection
                    displaySection
                }
                .formStyle(.grouped)
            }
        }
        .navigationTitle("Menu Bar")
    }

    // MARK: - Icon Style

    private var iconStyleSection: some View {
        Section("Icon Style") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 12) {
                ForEach(MenuBarIconStyle.allCases) { style in
                    iconStyleCell(style)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func iconStyleCell(_ style: MenuBarIconStyle) -> some View {
        let isSelected = viewModel.resolvedIconStyle == style
        return Button {
            viewModel.menuBarIconStyle = style.rawValue
        } label: {
            VStack(spacing: 6) {
                Image(systemName: style.previewIcon)
                    .font(.system(size: 22))
                    .frame(height: 28)
                Text(style.rawValue)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: isSelected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Layout

    private var layoutSection: some View {
        Section("Menu Bar Layout") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Item Spacing")
                    Spacer()
                    Text("\(Int(viewModel.menuBarItemSpacing)) pt")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Slider(value: $viewModel.menuBarItemSpacing, in: 0...20, step: 1)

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

    // MARK: - Display

    private var displaySection: some View {
        Section("Menu Bar Display") {
            Toggle("Show battery percentage", isOn: $viewModel.showPercentInMenuBar)
            Toggle("Show power (watts)", isOn: $viewModel.showWattsInMenuBar)
            Toggle("Show hardware battery percentage", isOn: $viewModel.showHardwarePercent)
            Text("Shows the raw battery percentage from hardware alongside the macOS-smoothed value.")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)

            Toggle("Show power flow diagram", isOn: $viewModel.showPowerFlow)
            Text("Animated diagram of power flowing between AC, system, and battery in the popover.")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Text("Update Interval")
                Spacer()
                Picker("", selection: $viewModel.menuBarUpdateInterval) {
                    Text("1s").tag(1.0)
                    Text("5s").tag(5.0)
                    Text("15s").tag(15.0)
                    Text("30s").tag(30.0)
                }
                .frame(width: 100)
            }
        }
    }
}
