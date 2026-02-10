import SwiftUI

/// Safety settings: hard floor, heat protection, on-quit behavior.
struct SafetyView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            MasonryLayout(columns: 2, spacing: 16) {
                dischargeProtectionCard
                heatProtectionCard
                onQuitCard
            }
            .padding(20)
        }
        .navigationTitle("Safety")
    }

    // MARK: - Discharge Protection

    private var dischargeProtectionCard: some View {
        MetricCard(title: "Discharge Protection", icon: Image(lucide: Lucide.shieldCheck), iconColor: .blue) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Hard Floor")
                    Spacer()
                    Picker("", selection: Binding(
                        get: { viewModel.hardFloor },
                        set: { viewModel.updateHardFloor($0) }
                    )) {
                        ForEach([10, 15, 20, 25, 30], id: \.self) { val in
                            Text("\(val)%").tag(val)
                        }
                    }
                    .frame(width: 100)
                }

                Text("Battery will never be drained below this level.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Heat Protection

    private var heatProtectionCard: some View {
        MetricCard(title: "Heat Protection", icon: Image(systemName: "thermometer.sun.fill"), iconColor: .red) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Enable Heat Protection", isOn: Binding(
                    get: { viewModel.heatProtectionEnabled },
                    set: { viewModel.updateHeatProtection($0) }
                ))
                .toggleStyle(.pill)

                Text("Automatically pause charging when battery temperature is too high.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)

                if viewModel.heatProtectionEnabled {
                    HStack {
                        Text("Temperature Threshold")
                        Spacer()
                        Picker("", selection: Binding(
                            get: { viewModel.heatThresholdCelsius },
                            set: { viewModel.updateHeatThreshold($0) }
                        )) {
                            ForEach(Array(stride(from: 30.0, through: 45.0, by: 1.0)), id: \.self) { val in
                                Text("\(Int(val))\u{00B0}C").tag(val)
                            }
                        }
                        .frame(width: 100)
                    }
                }
            }
        }
    }

    // MARK: - On Quit

    private var onQuitCard: some View {
        MetricCard(title: "On Quit", icon: Image(systemName: "power"), iconColor: .secondary) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Reset charging to default when app quits", isOn: $viewModel.autoResetOnQuit)
                    .toggleStyle(.pill)
            }
        }
    }
}
