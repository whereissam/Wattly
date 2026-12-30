import SwiftUI
import WattlyKit

// MARK: - View model

/// Polls the unified power/thermal picture. All reads are unprivileged (ProcessInfo,
/// pmset, SMC reads), so this needs no helper — it opens its own SMC connection.
@MainActor
final class PowerTelemetryViewModel: ObservableObject {
    @Published var snapshot: PowerSnapshot?
    @Published var smcAvailable: Bool

    private let reader: PowerReader?
    private var pollTask: Task<Void, Never>?

    init() {
        if let client = try? SMCClient() {
            reader = PowerReader(backend: client)
            smcAvailable = true
        } else {
            reader = nil
            smcAvailable = false
        }
    }

    func start() {
        guard pollTask == nil, let reader else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                // snapshot() forks pmset + reads SMC — keep it off the main actor.
                let snap = await Task.detached(priority: .utility) { reader.snapshot() }.value
                self?.snapshot = snap
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
    }
}

// MARK: - View

struct PowerTelemetryView: View {
    @StateObject private var model = PowerTelemetryViewModel()

    var body: some View {
        ZStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    if !model.smcAvailable {
                        unavailableCard
                    } else if let snap = model.snapshot {
                        thermalCard(snap)
                        cpuCard(snap)
                        powerCard(snap)
                    } else {
                        loadingCard
                    }
                }
                .padding(20)
            }
        }
        .navigationTitle("Power & Thermal")
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }

    // MARK: - Cards

    private var loadingCard: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("Reading power & thermal state…").scaledFont(.callout).foregroundStyle(.secondary)
        }
        .glassCard(.standard)
    }

    private var unavailableCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("SMC unavailable")
                .scaledFont(.title3, weight: .semibold)
            Text("Wattly couldn't open a connection to the System Management Controller, so live power telemetry isn't available on this machine.")
                .scaledFont(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .glassCard(.standard)
    }

    private func thermalCard(_ snap: PowerSnapshot) -> some View {
        let pressure = snap.thermalPressure
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Thermal pressure")
                        .scaledFont(.caption, weight: .semibold)
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    Text(localized: pressure.displayName)
                        .scaledFont(size: 28, weight: .semibold, design: .rounded)
                        .foregroundStyle(pressure.tint)
                }
                Spacer()
                Circle().fill(pressure.tint).frame(width: 14, height: 14)
                    .padding(.top, 6)
            }
            Text(localized: pressure.explanation)
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .glassCard(.prominent, tint: pressure.tint)
    }

    private func cpuCard(_ snap: PowerSnapshot) -> some View {
        let cpu = snap.cpu
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("CPU speed")
                    .scaledFont(.headline)
                Spacer()
                Text(cpu.recorded ? "\(cpu.speedLimitPercent ?? 100)%" : "100%")
                    .scaledFont(.title3, weight: .semibold, monospacedDigit: true)
                    .foregroundStyle(cpu.isThrottled ? Color.orange : Brand.greenBright)
            }
            BrandProgressBar(value: Double(cpu.recorded ? (cpu.speedLimitPercent ?? 100) : 100) / 100,
                             tint: cpu.isThrottled ? .orange : nil)
            metricGrid {
                if let scheduler = cpu.schedulerLimitPercent {
                    metric("Scheduler", "\(scheduler)%")
                }
                if let cpus = cpu.availableCPUs {
                    metric("Available cores", "\(cpus)")
                }
            }
            Text(cpu.isThrottled
                 ? "The CPU is running below full clock speed due to thermal or power limits."
                 : "The CPU is running at full speed — no throttling recorded.")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .glassCard(.standard)
    }

    private func powerCard(_ snap: PowerSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Power rails")
                .scaledFont(.headline)
            metricGrid {
                metric("System", snap.systemPowerWatts.map { String(format: "%.1f W", $0) } ?? "—")
                metric("Adapter (DC-in)", snap.packagePowerWatts.map { String(format: "%.1f W", $0) } ?? "—")
                metric("Input", snap.inputPowerWatts.map { String(format: "%.1f W", $0) } ?? "—")
            }
            metricGrid {
                metric("Voltage", snap.inputVoltage.map { String(format: "%.2f V", $0) } ?? "—")
                metric("Current", snap.inputCurrent.map { String(format: "%.2f A", $0) } ?? "—")
            }
            Text("Read directly from the SMC. Adapter and input rails read ~0 on battery — they measure charger delivery, not consumption.")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .glassCard(.standard)
    }

    /// Wraps onto more rows instead of pushing the card wider than the page
    /// (three values at the largest text size used to overflow on the right).
    private func metricGrid<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 16, alignment: .leading)],
                  alignment: .leading, spacing: 12, content: content)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(localized: label)
                .scaledFont(.caption2, weight: .semibold)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text(value)
                .scaledFont(.title3, weight: .semibold, monospacedDigit: true)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension ThermalPressure {
    var displayName: String {
        switch self {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        case .unknown: return "Unknown"
        }
    }

    var tint: Color {
        switch self {
        case .nominal: return .green
        case .fair: return .yellow
        case .serious: return .orange
        case .critical: return .red
        case .unknown: return .gray
        }
    }

    var explanation: String {
        switch self {
        case .nominal: return "The system has plenty of thermal headroom."
        case .fair: return "Thermals are slightly elevated but well within limits."
        case .serious: return "The system is hot and may be reducing performance to cool down."
        case .critical: return "The system is very hot and is actively throttling to protect hardware."
        case .unknown: return "Thermal state could not be determined."
        }
    }
}
