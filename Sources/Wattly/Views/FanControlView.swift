import SwiftUI
import WattlyKit

// MARK: - View model

/// Drives the fan UI: polls the helper for fan state and pushes policy changes.
/// Reuses the app's shared HelperClient connection.
@MainActor
final class FanViewModel: ObservableObject {
    @Published var snapshot: FanInfoSnapshot?
    @Published var errorMessage: String?
    @Published var isApplying = false

    private let helperClient: HelperClient
    private var pollTask: Task<Void, Never>?

    init(helperClient: HelperClient) {
        self.helperClient = helperClient
    }

    var hasFans: Bool { snapshot?.capabilities.hasControllableFans ?? false }

    /// Highest reported max RPM across fans, used to scale the curve editor / slider.
    var maxRPM: Double {
        let reported = snapshot?.fans.compactMap(\.maximumRPM).max() ?? 0
        return reported > 0 ? reported : 6000
    }

    var minRPM: Double {
        snapshot?.fans.compactMap(\.minimumRPM).min() ?? 0
    }

    func start() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
    }

    func refresh() async {
        do {
            snapshot = try await helperClient.getFanInfo()
            errorMessage = nil
        } catch {
            errorMessage = (error as NSError).localizedDescription
        }
    }

    func apply(_ policy: FanControlPolicy) async {
        isApplying = true
        defer { isApplying = false }
        do {
            try await helperClient.setFanPolicy(policy)
            errorMessage = nil
            await refresh()
        } catch {
            errorMessage = (error as NSError).localizedDescription
        }
    }
}

// MARK: - View

struct FanControlView: View {
    @ObservedObject var viewModel: AppViewModel
    @StateObject private var fan: FanViewModel

    @AppStorage("fanPolicyMode") private var modeRaw: String = "auto"
    @AppStorage("fanManualRPM") private var manualRPM: Double = 2500
    @AppStorage("fanCustomCurvePoints") private var curvePointsJSON: String = ""

    @State private var points: [FanCurvePoint] = FanControlView.defaultPoints
    /// Applies a manual speed shortly after the slider stops moving.
    @State private var applyDebounce: Task<Void, Never>?

    init(viewModel: AppViewModel) {
        self.viewModel = viewModel
        _fan = StateObject(wrappedValue: FanViewModel(helperClient: viewModel.sharedHelperClient))
    }

    enum Mode: String, CaseIterable, Identifiable {
        case auto, manual, curve
        var id: String { rawValue }
        var label: String {
            switch self {
            case .auto: return "Auto"
            case .manual: return "Manual"
            case .curve: return "Curve"
            }
        }
    }

    private var mode: Mode { Mode(rawValue: modeRaw) ?? .auto }

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor).opacity(0.0).ignoresSafeArea()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    if fan.snapshot == nil {
                        loadingCard
                    } else if !fan.hasFans {
                        noFansCard
                    } else {
                        overviewCard
                        if let reason = fan.snapshot?.safetyReason, fan.snapshot?.safetyLatched == true {
                            safetyBanner(reason)
                        }
                        modePicker
                        switch mode {
                        case .auto: autoCard
                        case .manual: manualCard
                        case .curve: curveCard
                        }
                    }
                    if let error = fan.errorMessage {
                        Text(error)
                            .scaledFont(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(20)
            }
        }
        .navigationTitle("Fans")
        .onAppear {
            loadPersistedPoints()
            fan.start()
        }
        .onDisappear { fan.stop() }
    }

    // MARK: - Cards

    private var loadingCard: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("Reading fan state…").scaledFont(.callout).foregroundStyle(.secondary)
        }
        .glassCard(.standard)
    }

    private var noFansCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No controllable fans")
                .scaledFont(.title3, weight: .semibold)
            Text("This Mac has no fans that Wattly can control (for example, a fanless MacBook Air). Temperature and charge features still work.")
                .scaledFont(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .glassCard(.standard)
    }

    private var overviewCard: some View {
        let snap = fan.snapshot
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Thermal")
                        .scaledFont(.caption, weight: .semibold)
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    Text(snap?.aggregatedTemperature.map { String(format: "%.0f°C", $0) } ?? "—")
                        .scaledFont(size: 30, weight: .semibold, design: .rounded)
                        .monospacedDigit()
                    Text("Hottest aggregated sensor")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    badge(title: "Policy: \(snap?.policy.label ?? "—")", tint: Brand.accent)
                    if snap?.safetyLatched == true {
                        badge(title: "Safety guard active", tint: .red)
                    }
                }
            }
            Divider()
            HStack(spacing: 16) {
                ForEach(snap?.fans ?? [], id: \.index) { status in
                    fanStat(status)
                }
            }
        }
        .glassCard(.prominent, tint: Brand.accent)
    }

    private func fanStat(_ status: FanStatus) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Fan \(status.index)")
                .scaledFont(.caption, weight: .semibold)
                .foregroundStyle(.secondary)
            Text(status.actualRPM.map { "\(Int($0)) rpm" } ?? "—")
                .scaledFont(.title3, weight: .semibold, monospacedDigit: true)
            Text(status.targetRPM.map { "target \(Int($0))" } ?? "—")
                .scaledFont(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func safetyBanner(_ reason: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Thermal safety guard forced fans back to system control")
                    .scaledFont(.callout, weight: .semibold)
                Text(localized: reason)
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .glassCard(.standard, tint: .orange)
    }

    private var modePicker: some View {
        PillSegmentedPicker(
            selection: Binding(
                get: { mode },
                set: { newMode in
                    modeRaw = newMode.rawValue
                    Task { await applyCurrentMode() }
                }
            ),
            options: Mode.allCases,
            label: { $0.label }
        )
        .accessibilityLabel("Fan mode")
    }

    private var autoCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("System control")
                .scaledFont(.headline)
            Text("macOS manages fan speed automatically. This is the default, safe state.")
                .scaledFont(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .glassCard(.standard)
    }

    private var manualCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Manual target")
                    .scaledFont(.headline)
                Spacer()
            }
            StyledSlider(value: $manualRPM, range: sliderRange, step: 50, suffix: " rpm")
                .onChange(of: manualRPM) { _, rpm in
                    applyDebounce?.cancel()
                    applyDebounce = Task {
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        guard !Task.isCancelled else { return }
                        await fan.apply(.manual(rpm: rpm))
                    }
                }
            Text("The thermal safety guard still overrides manual speeds if temperatures exceed the ceiling.")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .glassCard(.standard)
    }

    private var curveCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Temperature → RPM curve")
                    .scaledFont(.headline)
                Spacer()
                Menu("Presets") {
                    Button("Quiet") { applyPreset(.quiet(maxRPM: fan.maxRPM)) }
                    Button("Full speed") { applyPreset(.full(maxRPM: fan.maxRPM)) }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            FanCurveEditor(
                points: $points,
                maxRPM: fan.maxRPM,
                currentTemperature: fan.snapshot?.aggregatedTemperature
            )
            .frame(height: 240)

            HStack(spacing: 10) {
                Button {
                    addPoint()
                } label: { Label("Add point", systemImage: "plus") }
                    .buttonStyle(.capsuleSmall)
                Button {
                    removeLastInteriorPoint()
                } label: { Label("Remove point", systemImage: "minus") }
                    .buttonStyle(.capsuleSmall)
                    .disabled(points.count <= 2)
                Spacer()
                Button {
                    Task { await applyCurve() }
                } label: {
                    if fan.isApplying { ProgressView().controlSize(.small) }
                    else { Text("Apply curve") }
                }
                .buttonStyle(.capsuleProminentSmall)
            }
        }
        .glassCard(.standard)
    }

    private func badge(title: String, tint: Color) -> some View {
        Text(localized: title)
            .scaledFont(.caption, weight: .semibold)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tint.opacity(0.16), in: Capsule())
            .foregroundStyle(tint)
    }

    // MARK: - Logic

    private var sliderRange: ClosedRange<Double> {
        let lo = max(0, fan.minRPM)
        let hi = max(lo + 500, fan.maxRPM)
        return lo...hi
    }

    private func applyCurrentMode() async {
        switch mode {
        case .auto: await fan.apply(.auto)
        case .manual: await fan.apply(.manual(rpm: manualRPM))
        case .curve: await applyCurve()
        }
    }

    private func applyCurve() async {
        guard let curve = buildCurve() else {
            fan.errorMessage = "Curve needs at least two points at different temperatures."
            return
        }
        persistPoints()
        await fan.apply(.curve(curve))
    }

    private func applyPreset(_ curve: FanCurve) {
        points = curve.points
        persistPoints()
        Task { await fan.apply(.curve(curve)) }
    }

    private func buildCurve() -> FanCurve? {
        try? FanCurve(
            name: "custom",
            points: points,
            hysteresisCelsius: 3,
            slewRateRPMPerSecond: 400
        )
    }

    private func addPoint() {
        let sorted = points.sorted { $0.temperatureCelsius < $1.temperatureCelsius }
        guard let first = sorted.first, let last = sorted.last else { return }
        let midTemp = (first.temperatureCelsius + last.temperatureCelsius) / 2
        let midRPM = FanCurveEngine.interpolate(points: sorted, temperature: midTemp)
        points = (sorted + [FanCurvePoint(midTemp + 0.5, midRPM)])
            .sorted { $0.temperatureCelsius < $1.temperatureCelsius }
    }

    private func removeLastInteriorPoint() {
        guard points.count > 2 else { return }
        let sorted = points.sorted { $0.temperatureCelsius < $1.temperatureCelsius }
        points = Array(sorted.dropLast(2)) + [sorted[sorted.count - 1]]
    }

    private func loadPersistedPoints() {
        guard
            !curvePointsJSON.isEmpty,
            let data = curvePointsJSON.data(using: .utf8),
            let decoded = try? JSONDecoder().decode([FanCurvePoint].self, from: data),
            decoded.count >= 2
        else {
            return
        }
        points = decoded
    }

    private func persistPoints() {
        if let data = try? JSONEncoder().encode(points), let json = String(data: data, encoding: .utf8) {
            curvePointsJSON = json
        }
    }

    static let defaultPoints: [FanCurvePoint] = [
        FanCurvePoint(50, 1500),
        FanCurvePoint(75, 2800),
        FanCurvePoint(90, 4200),
        FanCurvePoint(100, 6000)
    ]
}

// MARK: - Curve editor

/// Interactive temperature→RPM curve editor with draggable points.
private struct FanCurveEditor: View {
    @Binding var points: [FanCurvePoint]
    let maxRPM: Double
    let currentTemperature: Double?

    private let tMin: Double = 30
    private let tMax: Double = 110

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.ultraThinMaterial)

                gridAndAxes(size: size)

                // Curve line
                curvePath(size: size)
                    .stroke(Brand.accent, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))

                // Current temperature marker
                if let temp = currentTemperature, temp >= tMin, temp <= tMax {
                    let x = xFor(temp: temp, width: size.width)
                    Path { p in
                        p.move(to: CGPoint(x: x, y: 0))
                        p.addLine(to: CGPoint(x: x, y: size.height))
                    }
                    .stroke(Color.orange.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }

                // Draggable handles
                ForEach(points.indices, id: \.self) { index in
                    handle(index: index, size: size)
                }
            }
        }
    }

    private func handle(index: Int, size: CGSize) -> some View {
        let point = points[index]
        let pos = CGPoint(
            x: xFor(temp: point.temperatureCelsius, width: size.width),
            y: yFor(rpm: point.rpm, height: size.height)
        )
        return Circle()
            .fill(Brand.accent)
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .frame(width: 14, height: 14)
            .position(pos)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        update(index: index, location: value.location, size: size)
                    }
            )
    }

    private func update(index: Int, location: CGPoint, size: CGSize) {
        let sorted = points.enumerated().sorted { $0.element.temperatureCelsius < $1.element.temperatureCelsius }
        let order = sorted.map(\.offset).firstIndex(of: index) ?? 0

        var newTemp = tempFor(x: location.x, width: size.width)
        let newRPM = rpmFor(y: location.y, height: size.height)

        // Keep temperature strictly between neighbours so points never cross.
        let sortedPoints = sorted.map(\.element)
        if order > 0 {
            newTemp = max(newTemp, sortedPoints[order - 1].temperatureCelsius + 0.5)
        }
        if order < sortedPoints.count - 1 {
            newTemp = min(newTemp, sortedPoints[order + 1].temperatureCelsius - 0.5)
        }
        points[index] = FanCurvePoint(newTemp.rounded(), newRPM.rounded())
    }

    private func curvePath(size: CGSize) -> Path {
        let sorted = points.sorted { $0.temperatureCelsius < $1.temperatureCelsius }
        var path = Path()
        for (i, point) in sorted.enumerated() {
            let pt = CGPoint(
                x: xFor(temp: point.temperatureCelsius, width: size.width),
                y: yFor(rpm: point.rpm, height: size.height)
            )
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        return path
    }

    @ViewBuilder
    private func gridAndAxes(size: CGSize) -> some View {
        ZStack {
            ForEach(Array(stride(from: tMin, through: tMax, by: 20)), id: \.self) { temp in
                let x = xFor(temp: temp, width: size.width)
                Path { p in
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: size.height))
                }
                .stroke(.quaternary, lineWidth: 0.5)
                Text("\(Int(temp))°")
                    .scaledFont(.caption2)
                    .foregroundStyle(.tertiary)
                    .position(x: x, y: size.height - 8)
            }
        }
    }

    // Coordinate mapping
    private func xFor(temp: Double, width: CGFloat) -> CGFloat {
        CGFloat((temp - tMin) / (tMax - tMin)) * width
    }
    private func tempFor(x: CGFloat, width: CGFloat) -> Double {
        let clamped = min(max(x, 0), width)
        return tMin + Double(clamped / max(width, 1)) * (tMax - tMin)
    }
    private func yFor(rpm: Double, height: CGFloat) -> CGFloat {
        height - CGFloat(min(rpm, maxRPM) / max(maxRPM, 1)) * height
    }
    private func rpmFor(y: CGFloat, height: CGFloat) -> Double {
        let clamped = min(max(y, 0), height)
        return Double((height - clamped) / max(height, 1)) * maxRPM
    }
}
