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
    /// The curve was edited and not applied yet.
    @State private var curveDirty = false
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
            case .auto: return "System"
            case .manual: return "Fixed speed"
            case .curve: return "By temperature"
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
        .onChange(of: fan.maxRPM) { _, maxRPM in
            // Nothing saved yet: start from Balanced, scaled to this Mac's fans.
            if curvePointsJSON.isEmpty, maxRPM > 0 {
                points = CurvePreset.balanced.curve(maxRPM: maxRPM).points
            }
        }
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
                    Text("Hottest sensor right now")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    badge(title: policyTitle(snap?.policy), tint: Brand.accent)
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
            VStack(alignment: .leading, spacing: 4) {
                Text("Fan speed follows temperature")
                    .scaledFont(.headline)
                Text("Pick a preset, or drag the dots: each dot sets how fast the fans run at that temperature.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            PillSegmentedPicker(
                selection: Binding(
                    get: { matchingPreset ?? .custom },
                    set: { preset in
                        guard preset != .custom else { return }
                        applyPreset(preset.curve(maxRPM: fan.maxRPM))
                    }
                ),
                options: matchingPreset == nil ? CurvePreset.allCases : CurvePreset.presets,
                label: { $0.label }
            )

            FanCurveEditor(
                points: Binding(get: { points }, set: { points = $0; curveDirty = true }),
                maxRPM: fan.maxRPM,
                currentTemperature: fan.snapshot?.aggregatedTemperature
            )
            .frame(height: 260)

            if let line = nowSummary {
                Text(line)
                    .scaledFont(.callout, monospacedDigit: true)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Button {
                    addPoint()
                } label: { Label("Add dot", systemImage: "plus") }
                    .buttonStyle(.capsuleSmall)
                Button {
                    removeLastInteriorPoint()
                } label: { Label("Remove dot", systemImage: "minus") }
                    .buttonStyle(.capsuleSmall)
                    .disabled(points.count <= 2)
                Spacer()
                if curveDirty || fan.isApplying {
                    Text("Not applied yet")
                        .scaledFont(.caption)
                        .foregroundStyle(.orange)
                    Button {
                        Task { await applyCurve() }
                    } label: {
                        if fan.isApplying { ProgressView().controlSize(.small) }
                        else { Text("Apply") }
                    }
                    .buttonStyle(.capsuleProminentSmall)
                } else if case .curve? = fan.snapshot?.policy {
                    Label("In use", systemImage: "checkmark")
                        .scaledFont(.caption)
                        .foregroundStyle(Brand.greenBright)
                }
            }
        }
        .glassCard(.standard)
    }

    /// "Now 68°C → fans about 2,900 rpm (48%)".
    private var nowSummary: String? {
        guard let temp = fan.snapshot?.aggregatedTemperature, fan.maxRPM > 0 else { return nil }
        let rpm = FanCurveEngine.interpolate(points: points, temperature: temp)
        let pct = Int((rpm / fan.maxRPM * 100).rounded())
        return String(localized: "Now \(Int(temp.rounded()))°C → fans about \(Int(rpm.rounded())) rpm (\(pct)%)")
    }

    private func policyTitle(_ policy: FanControlPolicy?) -> String {
        switch policy {
        case .auto?, nil: return String(localized: "System control")
        case .manual(let rpm)?: return String(localized: "Fixed \(Int(rpm)) rpm")
        case .curve?: return String(localized: "By temperature")
        }
    }

    enum CurvePreset: String, CaseIterable, Identifiable {
        case quiet, balanced, cool, full, custom
        var id: String { rawValue }
        static let presets: [CurvePreset] = [.quiet, .balanced, .cool, .full]
        var label: String {
            switch self {
            case .quiet: return "Quiet"
            case .balanced: return "Balanced"
            case .cool: return "Cool"
            case .full: return "Full speed"
            case .custom: return "Custom"
            }
        }
        func curve(maxRPM: Double) -> FanCurve {
            func make(_ name: String, _ pts: [(Double, Double)]) -> FanCurve {
                try! FanCurve(name: name,
                              points: pts.map { FanCurvePoint($0.0, ($0.1 * maxRPM).rounded()) },
                              hysteresisCelsius: 3, slewRateRPMPerSecond: 400)
            }
            switch self {
            case .quiet: return .quiet(maxRPM: maxRPM)
            case .full: return .full(maxRPM: maxRPM)
            case .balanced, .custom: return make("balanced", [(50, 0.25), (75, 0.47), (90, 0.7), (100, 1)])
            case .cool: return make("cool", [(40, 0.35), (65, 0.65), (80, 1)])
            }
        }
    }

    /// The preset the current dots match, if any.
    private var matchingPreset: CurvePreset? {
        CurvePreset.presets.first { preset in
            let ref = preset.curve(maxRPM: fan.maxRPM).points
            guard ref.count == points.count else { return false }
            return zip(ref, points).allSatisfy {
                abs($0.temperatureCelsius - $1.temperatureCelsius) < 0.5 && abs($0.rpm - $1.rpm) < 1
            }
        }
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
        curveDirty = false
    }

    private func applyPreset(_ curve: FanCurve) {
        points = curve.points
        persistPoints()
        curveDirty = false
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
        curveDirty = true
    }

    private func removeLastInteriorPoint() {
        guard points.count > 2 else { return }
        let sorted = points.sorted { $0.temperatureCelsius < $1.temperatureCelsius }
        points = Array(sorted.dropLast(2)) + [sorted[sorted.count - 1]]
        curveDirty = true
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

/// Temperature (x) → fan speed (y, % of max) chart with draggable dots.
/// Labelled axes, the current temperature, and the speed it gives.
private struct FanCurveEditor: View {
    @Binding var points: [FanCurvePoint]
    let maxRPM: Double
    let currentTemperature: Double?

    @State private var dragging: Int?

    private let tMin: Double = 30
    private let tMax: Double = 110
    /// Room for the axis labels around the plot.
    private let inset = EdgeInsets(top: 34, leading: 48, bottom: 36, trailing: 14)

    var body: some View {
        GeometryReader { geo in
            let plot = CGRect(x: inset.leading, y: inset.top,
                              width: max(1, geo.size.width - inset.leading - inset.trailing),
                              height: max(1, geo.size.height - inset.top - inset.bottom))
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.03))

                grid(plot)

                // Area + line
                areaPath(plot)
                    .fill(LinearGradient(colors: [Brand.accent.opacity(0.28), Brand.accent.opacity(0.02)],
                                         startPoint: .top, endPoint: .bottom))
                linePath(plot)
                    .stroke(Brand.greenBright, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                nowMarker(plot)

                ForEach(points.indices, id: \.self) { index in
                    handle(index: index, plot: plot)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Fan curve")
        .accessibilityValue(points.sorted { $0.temperatureCelsius < $1.temperatureCelsius }
            .map { "\(Int($0.temperatureCelsius))°C \(percent($0.rpm))%" }.joined(separator: ", "))
    }

    // MARK: Pieces

    private func grid(_ plot: CGRect) -> some View {
        ZStack(alignment: .topLeading) {
            // Speed lines: 0, 50, 100 %
            ForEach([0.0, 0.5, 1.0], id: \.self) { f in
                let y = plot.maxY - CGFloat(f) * plot.height
                Path { p in
                    p.move(to: CGPoint(x: plot.minX, y: y))
                    p.addLine(to: CGPoint(x: plot.maxX, y: y))
                }
                .stroke(Color.primary.opacity(f == 0 ? 0.18 : 0.07), lineWidth: 1)
                Text("\(Int(f * 100))%")
                    .scaledFont(.caption2, monospacedDigit: true)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(width: inset.leading - 8, alignment: .trailing)
                    .position(x: (inset.leading - 8) / 2, y: y)
            }
            // Temperature ticks
            ForEach(Array(stride(from: 30.0, through: 110.0, by: 20.0)), id: \.self) { t in
                let x = xFor(t, plot)
                Text("\(Int(t))°")
                    .scaledFont(.caption2, monospacedDigit: true)
                    .foregroundStyle(.secondary)
                    .position(x: x, y: plot.maxY + 10)
            }
            // Axis titles
            Text("Fan speed")
                .scaledFont(.caption2, weight: .semibold)
                .foregroundStyle(.secondary)
                .fixedSize()
                .padding(.leading, 10)
                .padding(.top, 8)
            Text("Temperature (°C)")
                .scaledFont(.caption2, weight: .semibold)
                .foregroundStyle(.secondary)
                .position(x: plot.midX, y: plot.maxY + 25)
        }
    }

    @ViewBuilder
    private func nowMarker(_ plot: CGRect) -> some View {
        if let temp = currentTemperature, temp >= tMin, temp <= tMax {
            let x = xFor(temp, plot)
            let rpm = FanCurveEngine.interpolate(points: points, temperature: temp)
            let y = yFor(rpm, plot)
            Path { p in
                p.move(to: CGPoint(x: x, y: plot.minY))
                p.addLine(to: CGPoint(x: x, y: plot.maxY))
            }
            .stroke(Color.orange.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
            Circle()
                .fill(Color.orange)
                .frame(width: 8, height: 8)
                .position(x: x, y: y)
            Text("Now \(Int(temp.rounded()))°")
                .scaledFont(.caption2, weight: .semibold, monospacedDigit: true)
                .foregroundStyle(.orange)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color.orange.opacity(0.14), in: Capsule())
                .fixedSize()
                .position(x: min(max(x, plot.minX + 60), plot.maxX - 30), y: plot.minY - 12)
        }
    }

    private func handle(index: Int, plot: CGRect) -> some View {
        let point = points[index]
        let pos = CGPoint(x: xFor(point.temperatureCelsius, plot), y: yFor(point.rpm, plot))
        let active = dragging == index
        return ZStack {
            Circle()
                .fill(Brand.greenBright)
                .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 2))
                .frame(width: active ? 16 : 12, height: active ? 16 : 12)
                .position(pos)
            if active {
                Text("\(Int(point.temperatureCelsius))°C → \(percent(point.rpm))% · \(Int(point.rpm)) rpm")
                    .scaledFont(.caption2, weight: .semibold, monospacedDigit: true)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(.regularMaterial, in: Capsule())
                    .fixedSize()
                    .position(x: min(max(pos.x, plot.minX + 70), plot.maxX - 70), y: max(pos.y - 18, plot.minY + 4))
            }
        }
        .contentShape(Rectangle().size(width: 28, height: 28).offset(x: pos.x - 14, y: pos.y - 14))
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    dragging = index
                    update(index: index, location: value.location, plot: plot)
                }
                .onEnded { _ in dragging = nil }
        )
        .onHover { inside in
            if inside { NSCursor.openHand.push() } else { NSCursor.pop() }
        }
    }

    // MARK: Paths

    /// Screen points of the curve, held flat to both edges like the engine does.
    private func curvePoints(_ plot: CGRect) -> [CGPoint] {
        let sorted = points.sorted { $0.temperatureCelsius < $1.temperatureCelsius }
        guard let first = sorted.first, let last = sorted.last else { return [] }
        var pts = [CGPoint(x: plot.minX, y: yFor(first.rpm, plot))]
        pts += sorted.map { CGPoint(x: xFor($0.temperatureCelsius, plot), y: yFor($0.rpm, plot)) }
        pts.append(CGPoint(x: plot.maxX, y: yFor(last.rpm, plot)))
        return pts
    }

    private func linePath(_ plot: CGRect) -> Path {
        var path = Path()
        path.addLines(curvePoints(plot))
        return path
    }

    private func areaPath(_ plot: CGRect) -> Path {
        var path = Path()
        let pts = curvePoints(plot)
        guard !pts.isEmpty else { return path }
        path.move(to: CGPoint(x: plot.minX, y: plot.maxY))
        path.addLines(pts)
        path.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
        path.closeSubpath()
        return path
    }

    // MARK: Editing

    private func update(index: Int, location: CGPoint, plot: CGRect) {
        let sorted = points.enumerated().sorted { $0.element.temperatureCelsius < $1.element.temperatureCelsius }
        let order = sorted.map(\.offset).firstIndex(of: index) ?? 0
        let sortedPoints = sorted.map(\.element)

        var newTemp = tempFor(location.x, plot)
        let newRPM = rpmFor(location.y, plot)
        // Keep each dot between its neighbours so the curve never folds back.
        if order > 0 { newTemp = max(newTemp, sortedPoints[order - 1].temperatureCelsius + 1) }
        if order < sortedPoints.count - 1 { newTemp = min(newTemp, sortedPoints[order + 1].temperatureCelsius - 1) }
        points[index] = FanCurvePoint(newTemp.rounded(), (newRPM / 50).rounded() * 50)
    }

    // MARK: Mapping

    private func percent(_ rpm: Double) -> Int { Int((min(rpm, maxRPM) / max(maxRPM, 1) * 100).rounded()) }
    private func xFor(_ temp: Double, _ plot: CGRect) -> CGFloat {
        plot.minX + CGFloat((min(max(temp, tMin), tMax) - tMin) / (tMax - tMin)) * plot.width
    }
    private func tempFor(_ x: CGFloat, _ plot: CGRect) -> Double {
        tMin + Double((min(max(x, plot.minX), plot.maxX) - plot.minX) / plot.width) * (tMax - tMin)
    }
    private func yFor(_ rpm: Double, _ plot: CGRect) -> CGFloat {
        plot.maxY - CGFloat(min(max(rpm, 0), maxRPM) / max(maxRPM, 1)) * plot.height
    }
    private func rpmFor(_ y: CGFloat, _ plot: CGRect) -> Double {
        Double((plot.maxY - min(max(y, plot.minY), plot.maxY)) / plot.height) * maxRPM
    }
}
