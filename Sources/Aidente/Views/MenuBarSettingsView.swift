import SwiftUI

/// Menu bar display settings: icon style, spacing, percent, watts, hardware %, power flow, update interval.
struct MenuBarSettingsView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            MasonryLayout(columns: 2, spacing: 16) {
                iconStyleCard
                layoutCard
                displayCard
            }
            .padding(20)
        }
        .navigationTitle("Menu Bar")
    }

    // MARK: - Icon Style

    private var iconStyleCard: some View {
        MetricCard(title: "Icon Style", icon: Image(systemName: "paintbrush.fill"), iconColor: .purple) {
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
        return VStack(spacing: 6) {
            Image(systemName: style.previewIcon)
                .font(.system(size: 22))
                .frame(height: 28)
            Text(style.rawValue)
                .font(.system(size: 10, weight: .medium))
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

    // MARK: - Layout

    private var layoutCard: some View {
        MetricCard(title: "Menu Bar Layout", icon: Image(systemName: "ruler.fill"), iconColor: .indigo) {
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

    private var displayCard: some View {
        MetricCard(title: "Menu Bar Display", icon: Image(systemName: "eye.fill"), iconColor: .blue) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Show battery percentage", isOn: $viewModel.showPercentInMenuBar)
                    .toggleStyle(.pill)
                Toggle("Show power (watts)", isOn: $viewModel.showWattsInMenuBar)
                    .toggleStyle(.pill)

                Toggle("Show hardware battery percentage", isOn: $viewModel.showHardwarePercent)
                    .toggleStyle(.pill)
                Text("Shows the raw battery percentage from hardware alongside the macOS-smoothed value.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Show power flow diagram", isOn: $viewModel.showPowerFlow)
                    .toggleStyle(.pill)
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
}
