import Foundation
import BatteryKit

/// A completed battery benchmark run — one continuous on-battery discharge.
/// Used to compare real-world runtime as the battery ages over time.
public struct BenchmarkResult: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// When the run finished.
    public let date: Date
    public let startPercent: Int
    public let endPercent: Int
    /// Active (awake, on-battery) discharge time in seconds.
    public let durationSeconds: TimeInterval
    /// Mean battery power draw over the run, in watts.
    public let averageWatts: Double
    /// Mean battery temperature over the run (°C). 0 when unknown.
    public let averageTemperature: Double

    public init(id: UUID = UUID(), date: Date, startPercent: Int, endPercent: Int,
                durationSeconds: TimeInterval, averageWatts: Double, averageTemperature: Double) {
        self.id = id
        self.date = date
        self.startPercent = startPercent
        self.endPercent = endPercent
        self.durationSeconds = durationSeconds
        self.averageWatts = averageWatts
        self.averageTemperature = averageTemperature
    }

    /// Battery percentage consumed during the run.
    public var percentDrained: Int { startPercent - endPercent }

    /// Projected full 100% → 0% runtime at the observed rate, in seconds.
    /// This is the comparable headline number — it normalises runs that drained
    /// different amounts of the battery onto a common scale.
    public var projectedRuntimeSeconds: TimeInterval {
        guard percentDrained > 0 else { return 0 }
        return durationSeconds / Double(percentDrained) * 100.0
    }
}

/// Live progress of an in-flight benchmark, for the UI.
public struct BenchmarkLiveSnapshot: Sendable, Equatable {
    public let startPercent: Int
    public let currentPercent: Int
    public let floorPercent: Int
    public let elapsedSeconds: TimeInterval
    public let averageWatts: Double

    public var percentDrained: Int { startPercent - currentPercent }

    /// Progress toward the floor, 0…1.
    public var fraction: Double {
        let span = startPercent - floorPercent
        guard span > 0 else { return 0 }
        return min(max(Double(startPercent - currentPercent) / Double(span), 0), 1)
    }

    /// Projected full-charge runtime so far, in seconds (nil until something drains).
    public var projectedRuntimeSeconds: TimeInterval? {
        guard percentDrained > 0 else { return nil }
        return elapsedSeconds / Double(percentDrained) * 100.0
    }
}

/// The outcome of feeding a sample to ``BenchmarkEngine``.
public enum BenchmarkOutcome: Sendable, Equatable {
    case running
    case completed(BenchmarkResult)
    case aborted(String)
}

/// Pure state machine that turns a stream of on-battery samples into a single
/// ``BenchmarkResult``. No disk, no singletons, no timers — fully unit-testable
/// (mirrors ``ChargeSessionTracker`` / `AlertEngine`).
///
/// Methodology: the benchmark observes a continuous discharge while on battery
/// power. It never controls charging — it only measures. A run is invalidated
/// (aborted) if the charger is connected or the Mac sleeps/pauses long enough to
/// break the measurement window, keeping every recorded result comparable.
public final class BenchmarkEngine: @unchecked Sendable {

    /// Stop and record once the battery reaches this level.
    public var floorPercent: Int = 10
    /// A run is only recorded if it drained at least this much battery.
    public var minDrainPercent: Int = 5
    /// A gap larger than this between samples means the Mac slept or the app was
    /// suspended — the run is aborted so sleep time never skews the rate.
    public var maxSampleGap: TimeInterval = 300

    private struct Run {
        let start: Date
        let startPercent: Int
        var lastDate: Date
        var lastPercent: Int
        var wattsSum: Double
        var wattsCount: Int
        var tempSum: Double
        var tempCount: Int
    }

    private var run: Run?

    public init() {}

    public var isRunning: Bool { run != nil }

    /// Begin a run. Returns `.aborted` immediately if on AC, else `.running`.
    public func start(percent: Int, isACConnected: Bool, date: Date) -> BenchmarkOutcome {
        guard !isACConnected else {
            return .aborted("Unplug the charger to run the benchmark.")
        }
        run = Run(start: date, startPercent: percent, lastDate: date, lastPercent: percent,
                  wattsSum: 0, wattsCount: 0, tempSum: 0, tempCount: 0)
        return .running
    }

    /// Feed one battery sample. Returns `.completed` when the floor is reached,
    /// `.aborted` if the run was invalidated, else `.running`.
    public func record(percent: Int, watts: Double, temp: Double,
                       isACConnected: Bool, date: Date) -> BenchmarkOutcome {
        guard var r = run else { return .aborted("Benchmark is not running.") }

        if isACConnected {
            run = nil
            return .aborted("Charger connected — the benchmark needs battery power.")
        }
        if date.timeIntervalSince(r.lastDate) > maxSampleGap {
            run = nil
            return .aborted("Mac slept or paused — the benchmark needs continuous use.")
        }

        r.lastDate = date
        r.lastPercent = percent
        if watts > 0 { r.wattsSum += watts; r.wattsCount += 1 }
        if temp > 0 { r.tempSum += temp; r.tempCount += 1 }
        run = r

        if percent <= floorPercent {
            return complete(at: date)
        }
        return .running
    }

    /// Manually finish the run (user pressed stop). Records a result if enough
    /// battery drained, otherwise aborts with a reason.
    public func stop(at date: Date) -> BenchmarkOutcome {
        complete(at: date)
    }

    /// Live aggregates for the UI, or nil when not running.
    public func liveSnapshot(at date: Date) -> BenchmarkLiveSnapshot? {
        guard let r = run else { return nil }
        let avg = r.wattsCount > 0 ? r.wattsSum / Double(r.wattsCount) : 0
        return BenchmarkLiveSnapshot(
            startPercent: r.startPercent,
            currentPercent: r.lastPercent,
            floorPercent: floorPercent,
            elapsedSeconds: date.timeIntervalSince(r.start),
            averageWatts: avg
        )
    }

    private func complete(at date: Date) -> BenchmarkOutcome {
        guard let r = run else { return .aborted("Benchmark is not running.") }
        run = nil

        let drained = r.startPercent - r.lastPercent
        guard drained >= minDrainPercent else {
            return .aborted("Not enough battery drained to record a result (need \(minDrainPercent)%).")
        }

        let avgWatts = r.wattsCount > 0 ? r.wattsSum / Double(r.wattsCount) : 0
        let avgTemp = r.tempCount > 0 ? r.tempSum / Double(r.tempCount) : 0
        let result = BenchmarkResult(
            date: date,
            startPercent: r.startPercent,
            endPercent: r.lastPercent,
            durationSeconds: date.timeIntervalSince(r.start),
            averageWatts: avgWatts,
            averageTemperature: avgTemp
        )
        return .completed(result)
    }
}
