import SwiftUI
import WattlyKit

/// Battery benchmark — runs a standardized on-battery discharge test and records
/// the projected full-charge runtime so it can be compared over time.
struct BenchmarkView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                benchmarkSection
                Divider()
                methodologySection
                if !viewModel.benchmarkResults.isEmpty {
                    Divider()
                    resultsSection
                }
            }
            .padding(24)
        }
        .navigationTitle("Benchmark")
        .onAppear { viewModel.loadBenchmarkResults() }
    }

    // MARK: - Run Control

    private var benchmarkSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionRow(Image(lucide: Lucide.chartBar), "Battery Benchmark",
                       tooltip: "Measures how long your battery lasts by observing a real discharge, then projects full-charge runtime so you can track battery aging.") {
                if viewModel.isBenchmarking {
                    Button("Stop") {
                        viewModel.cancelBenchmark()
                    }
                    .buttonStyle(.destructiveCapsuleSmall)
                } else {
                    Button {
                        viewModel.startBenchmark()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "play.fill")
                                .scaledFont(.caption2)
                            Text("Start Benchmark")
                        }
                    }
                    .buttonStyle(.capsuleProminentSmall)
                    .disabled(!viewModel.canStartBenchmark)
                }
            }

            if viewModel.isBenchmarking {
                runningContent
            } else {
                if let message = viewModel.benchmarkMessage {
                    StatusPill(text: message, color: Brand.accent)
                }
                idleHint
            }
        }
    }

    @ViewBuilder
    private var runningContent: some View {
        let progress = viewModel.benchmarkProgress

        GroupedCard {
            VStack(alignment: .leading, spacing: 12) {
                ProgressView(value: progress?.fraction ?? 0)
                    .tint(.green)

                HStack(spacing: 0) {
                    metric("From", progress.map { "\($0.startPercent)%" } ?? "–")
                    metricDivider
                    metric("Now", progress.map { "\($0.currentPercent)%" } ?? "–")
                    metricDivider
                    metric("Target", "\(progress?.floorPercent ?? 10)%")
                }

                HStack(spacing: 0) {
                    metric("Elapsed", progress.map { formatDuration($0.elapsedSeconds) } ?? "–")
                    metricDivider
                    metric("Avg draw", progress.map { String(format: "%.1f W", $0.averageWatts) } ?? "–")
                    metricDivider
                    metric("Projected", projectedString(progress?.projectedRuntimeSeconds))
                }
            }
        }

        Text("Keep using your Mac normally on battery power. The benchmark stops if you plug in or the Mac sleeps.")
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
    }

    private var idleHint: some View {
        Text(viewModel.canStartBenchmark
             ? "Unplug and run a benchmark to measure your battery's real-world runtime. Run it the same way each time for comparable results."
             : "Connect to battery power (unplug the charger) to run a benchmark.")
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .scaledFont(.callout, weight: .semibold, monospacedDigit: true)
            Text(localized: label)
                .scaledFont(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var metricDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(width: 1, height: 24)
    }

    // MARK: - Methodology

    private var methodologySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(Image(lucide: Lucide.fileText), "How it works")

            GroupedCard {
                VStack(alignment: .leading, spacing: 8) {
                    methodologyRow("Unplug and start the benchmark while on battery power.")
                    methodologyRow("Wattly watches the discharge and measures average power draw and temperature.")
                    methodologyRow("It stops automatically at 10%, or when you press Stop, then projects how long a full charge would last.")
                    methodologyRow("Compare runs over weeks and months to see how your battery ages. Everything stays on your Mac.")
                }
            }
        }
    }

    private func methodologyRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "circle.fill")
                .scaledFont(size: 5)
                .foregroundStyle(.tertiary)
                .padding(.top, 6)
            Text(localized: text)
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Results

    private var resultsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(Image(lucide: Lucide.trendingUp), "Past Benchmarks")

            GroupedCard {
                VStack(spacing: 0) {
                    let results = viewModel.benchmarkResults
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, result in
                        if index > 0 { Divider() }
                        resultRow(result, previous: index + 1 < results.count ? results[index + 1] : nil)
                    }
                }
            }
        }
    }

    private func resultRow(_ result: BenchmarkResult, previous: BenchmarkResult?) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(formatDuration(result.projectedRuntimeSeconds))
                        .scaledFont(.callout, weight: .semibold, monospacedDigit: true)
                    Text("projected")
                        .scaledFont(.caption2)
                        .foregroundStyle(.tertiary)
                    if let trend = trend(result, previous: previous) {
                        HStack(spacing: 1) {
                            Image(systemName: trend.up ? "arrow.up" : "arrow.down")
                            Text(formatDuration(trend.delta))
                        }
                        .scaledFont(.caption2)
                        .foregroundStyle(trend.up ? .green : .orange)
                    }
                }
                Text(result.date.formatted(date: .abbreviated, time: .shortened))
                    .scaledFont(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                Text("\(result.startPercent)% → \(result.endPercent)% in \(formatDuration(result.durationSeconds))")
                    .scaledFont(.caption, monospacedDigit: true)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Text(String(format: "%.1f W avg", result.averageWatts))
                    if result.averageTemperature > 0 {
                        Text(String(format: "%.0f°C avg", result.averageTemperature))
                    }
                }
                .scaledFont(.caption2)
                .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 6)
    }

    // MARK: - Helpers

    private func trend(_ result: BenchmarkResult, previous: BenchmarkResult?) -> (up: Bool, delta: TimeInterval)? {
        guard let previous else { return nil }
        let delta = result.projectedRuntimeSeconds - previous.projectedRuntimeSeconds
        guard abs(delta) >= 60 else { return nil }
        return (up: delta > 0, delta: abs(delta))
    }

    private func projectedString(_ seconds: TimeInterval?) -> String {
        guard let seconds, seconds > 0 else { return "–" }
        return formatDuration(seconds)
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }
}
