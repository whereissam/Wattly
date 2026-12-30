import SwiftUI

/// Safety settings — AlDente-style vertical list layout.
struct SafetyView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        SettingsPage {
            dischargeProtectionSection
            onQuitSection
            heatPointer
        }
        .navigationTitle("Safety")
    }

    // MARK: - Discharge Protection

    private var dischargeProtectionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionRow(Image(systemName: "shield"), "Discharge Protection",
                       tooltip: "Battery will never be drained below this level.") {
                ValueStepper(
                    value: Binding(
                        get: { viewModel.hardFloor },
                        set: { viewModel.updateHardFloor($0) }
                    ),
                    range: 10...30,
                    step: 5,
                    label: { "\($0)%" }
                )
            }
            StatusPill(text: floorStatus, color: .secondary)
        }
    }

    private var floorStatus: String {
        let floor = viewModel.hardFloor
        if let pct = viewModel.batteryStatus?.currentPercent {
            return String(localized: "Never drained below \(floor)%. Now at \(pct)%.")
        }
        return String(localized: "Never drained below \(floor)%.")
    }

    // MARK: - On Quit

    private var onQuitSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionToggleRow(Image(systemName: "powerplug"), "Reset on Quit",
                             tooltip: "Reset charging to default when app quits.",
                             isOn: $viewModel.autoResetOnQuit)
            StatusPill(text: viewModel.autoResetOnQuit
                       ? String(localized: "Quitting Wattly hands charging back to macOS.")
                       : String(localized: "Quitting Wattly keeps the current charging state."),
                       color: .secondary)
        }
    }

    // MARK: - Heat

    /// Heat Protection lives on Charge Control now; say so instead of a second copy.
    private var heatPointer: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionRow(Image(systemName: "thermometer.sun"), "Heat Protection") {
                Text(viewModel.heatProtectionEnabled
                     ? String(format: String(localized: "On · above %lld°C"), Int(viewModel.heatThresholdCelsius))
                     : String(localized: "Off"))
                    .scaledFont(.callout, weight: .medium)
                    .foregroundStyle(.secondary)
            }
            StatusPill(text: viewModel.controlState?.isHeatProtectionActive == true
                       ? String(localized: "Charging paused — temperature too high.")
                       : String(localized: "Set it on the Charge Control page."),
                       color: viewModel.controlState?.isHeatProtectionActive == true ? .orange : .secondary)
        }
    }
}
