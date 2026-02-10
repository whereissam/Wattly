import SwiftUI

/// Menu bar display settings: percent, watts, hardware %, power flow, update interval.
struct MenuBarSettingsView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Form {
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
                .formStyle(.grouped)
            }
        }
        .navigationTitle("Menu Bar")
    }
}
