import Foundation
import BatteryKit

/// Stress level bucket derived from the raw score.
public enum StressLevel: String, Codable, Sendable {
    case low
    case medium
    case high

    public var displayName: String {
        switch self {
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        }
    }

    public var colorName: String {
        switch self {
        case .low: return "green"
        case .medium: return "yellow"
        case .high: return "red"
        }
    }

    public static func from(score: Int) -> StressLevel {
        switch score {
        case 0...30: return .low
        case 31...60: return .medium
        default: return .high
        }
    }
}

/// A daily stress score snapshot.
public struct DailyStressScore: Codable, Sendable {
    public let date: Date
    public let score: Int
    public let level: StressLevel
    public let hoursAbove90: Double
    public let avgChargingTemp: Double
    public let cyclesFraction: Double
    public let hoursHighChargeRate: Double
    public let hoursExtremeTemp: Double
    public let suggestion: String?
}

/// Accumulates intra-day battery telemetry and computes a daily stress score.
/// Score 0–100 (lower = better). Persists daily scores for trend analysis.
public final class StressScoreEngine: @unchecked Sendable {

    public static let shared = StressScoreEngine()

    // MARK: - Weights
    private static let weightAbove90: Double = 0.30
    private static let weightAvgTemp: Double = 0.25
    private static let weightCycles: Double = 0.20
    private static let weightHighRate: Double = 0.15
    private static let weightExtremeTemp: Double = 0.10

    // MARK: - Intra-day accumulators
    private var _samplesAbove90: Int = 0
    private var _totalSamples: Int = 0
    private var _chargingTempSum: Double = 0
    private var _chargingTempCount: Int = 0
    private var _samplesHighRate: Int = 0
    private var _samplesExtremeTemp: Int = 0
    private var _startCycleCount: Int?
    private var _currentCycleCount: Int = 0
    private var _currentDate: Date = Calendar.current.startOfDay(for: Date())

    // MARK: - Persistence
    private var _dailyScores: [DailyStressScore] = []
    private let lock = NSLock()
    private let calendar = Calendar.current
    private let saveQueue = DispatchQueue(label: "\(BundleIDs.app).stress-score.save")

    private static let fileURL: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Wattly", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("stress-scores.json")
    }()

    private init() {
        load()
    }

    // MARK: - Public API

    /// Feed a battery status sample. Call this on every power event (~every 30s).
    /// Automatically rolls over to a new day when the date changes.
    public func recordSample(status: BatteryStatus) {
        lock.lock()
        defer { lock.unlock() }

        let today = calendar.startOfDay(for: Date())

        // Day rollover: finalize yesterday's score, reset accumulators
        if today != _currentDate {
            if _totalSamples > 0 {
                let score = computeScoreLocked()
                _dailyScores.append(score)
                pruneOldScores()
                saveLocked()
            }
            resetAccumulatorsLocked()
            _currentDate = today
        }

        _totalSamples += 1

        // Track time above 90%
        if status.currentPercent > 90 {
            _samplesAbove90 += 1
        }

        // Track charging temperature
        if status.isCharging && status.temperature > 0 {
            _chargingTempSum += status.temperature
            _chargingTempCount += 1
        }

        // Track high charge rate (>50W)
        let watts = status.voltage * abs(status.amperage) / 1000.0
        if status.isCharging && watts > 50 {
            _samplesHighRate += 1
        }

        // Track extreme temperature (>40C)
        if status.temperature > 40 {
            _samplesExtremeTemp += 1
        }

        // Track cycles
        if _startCycleCount == nil {
            _startCycleCount = status.cycleCount
        }
        _currentCycleCount = status.cycleCount

        // Periodically save in-progress score to prevent data loss on quit
        if _totalSamples % 10 == 0 {
            saveLocked()
        }
    }

    /// Get today's current (in-progress) stress score.
    public func todayScore() -> DailyStressScore {
        lock.lock()
        defer { lock.unlock() }
        return computeScoreLocked()
    }

    /// All recorded daily scores (oldest first), for export.
    public func allScores() -> [DailyStressScore] {
        lock.lock()
        defer { lock.unlock() }
        return _dailyScores
    }

    /// Get the last N daily scores (newest first).
    public func recentScores(count: Int = 30) -> [DailyStressScore] {
        lock.lock()
        defer { lock.unlock() }
        return Array(_dailyScores.suffix(count).reversed())
    }

    /// Get scores for the last N days as (date, score) pairs for sparkline.
    public func sparklineData(days: Int = 7) -> [(date: Date, score: Int)] {
        lock.lock()
        let scores = Array(_dailyScores.suffix(days))
        lock.unlock()
        return scores.map { (date: $0.date, score: $0.score) }
    }

    /// Average score over the last N days.
    public func averageScore(days: Int = 7) -> Int? {
        lock.lock()
        let scores = Array(_dailyScores.suffix(days))
        lock.unlock()
        guard !scores.isEmpty else { return nil }
        let sum = scores.reduce(0) { $0 + $1.score }
        return sum / scores.count
    }

    // MARK: - Private

    private func computeScoreLocked() -> DailyStressScore {
        guard _totalSamples > 0 else {
            return DailyStressScore(
                date: _currentDate, score: 0, level: .low,
                hoursAbove90: 0, avgChargingTemp: 0, cyclesFraction: 0,
                hoursHighChargeRate: 0, hoursExtremeTemp: 0, suggestion: nil
            )
        }

        // Convert sample counts to hours (assuming ~30s per sample)
        let sampleIntervalHours = 30.0 / 3600.0
        let hoursAbove90 = Double(_samplesAbove90) * sampleIntervalHours
        let hoursHighRate = Double(_samplesHighRate) * sampleIntervalHours
        let hoursExtremeTemp = Double(_samplesExtremeTemp) * sampleIntervalHours
        let avgTemp = _chargingTempCount > 0 ? _chargingTempSum / Double(_chargingTempCount) : 25.0
        let cycles = Double(_currentCycleCount - (_startCycleCount ?? _currentCycleCount))

        // Normalize each factor to 0–100
        // Hours above 90%: 0h=0, 6h+=100
        let scoreAbove90 = min(hoursAbove90 / 6.0, 1.0) * 100
        // Avg charging temp: 25C=0, 45C=100
        let scoreTemp = min(max((avgTemp - 25.0) / 20.0, 0), 1.0) * 100
        // Cycles today: 0=0, 2+=100
        let scoreCycles = min(cycles / 2.0, 1.0) * 100
        // Hours at high charge rate: 0h=0, 3h+=100
        let scoreHighRate = min(hoursHighRate / 3.0, 1.0) * 100
        // Hours at extreme temp: 0h=0, 2h+=100
        let scoreExtremeTemp = min(hoursExtremeTemp / 2.0, 1.0) * 100

        let rawScore =
            scoreAbove90 * Self.weightAbove90 +
            scoreTemp * Self.weightAvgTemp +
            scoreCycles * Self.weightCycles +
            scoreHighRate * Self.weightHighRate +
            scoreExtremeTemp * Self.weightExtremeTemp

        let score = min(max(Int(rawScore), 0), 100)
        let level = StressLevel.from(score: score)

        // Generate suggestion based on top contributor
        let suggestion = generateSuggestion(
            score: score,
            scoreAbove90: scoreAbove90,
            scoreTemp: scoreTemp,
            scoreCycles: scoreCycles,
            scoreHighRate: scoreHighRate,
            scoreExtremeTemp: scoreExtremeTemp,
            avgTemp: avgTemp,
            hoursAbove90: hoursAbove90,
            hoursHighRate: hoursHighRate,
            hoursExtremeTemp: hoursExtremeTemp
        )

        return DailyStressScore(
            date: _currentDate,
            score: score,
            level: level,
            hoursAbove90: hoursAbove90,
            avgChargingTemp: avgTemp,
            cyclesFraction: cycles,
            hoursHighChargeRate: hoursHighRate,
            hoursExtremeTemp: hoursExtremeTemp,
            suggestion: suggestion
        )
    }

    private func generateSuggestion(
        score: Int,
        scoreAbove90: Double,
        scoreTemp: Double,
        scoreCycles: Double,
        scoreHighRate: Double,
        scoreExtremeTemp: Double,
        avgTemp: Double,
        hoursAbove90: Double,
        hoursHighRate: Double,
        hoursExtremeTemp: Double
    ) -> String? {
        guard score > 30 else { return nil }

        // Find the top contributor (all 5 factors)
        let contributors: [(String, Double)] = [
            ("above90", scoreAbove90 * Self.weightAbove90),
            ("temp", scoreTemp * Self.weightAvgTemp),
            ("cycles", scoreCycles * Self.weightCycles),
            ("highRate", scoreHighRate * Self.weightHighRate),
            ("extremeTemp", scoreExtremeTemp * Self.weightExtremeTemp),
        ]
        guard let top = contributors.max(by: { $0.1 < $1.1 }) else { return nil }

        switch top.0 {
        case "above90":
            return String(format: "Battery spent %.0fh above 90%% today \u{2014} consider lowering your charge limit", hoursAbove90)
        case "temp":
            return String(format: "Avg charging temp %.1f\u{00B0}C \u{2014} try improving airflow", avgTemp)
        case "cycles":
            return "Multiple charge cycles today \u{2014} consider keeping your Mac plugged in"
        case "highRate":
            return String(format: "%.0fh at high charge rate (>50W) \u{2014} consider slower charging", hoursHighRate)
        case "extremeTemp":
            return String(format: "%.0fh at extreme temperature (>40\u{00B0}C) \u{2014} improve ventilation", hoursExtremeTemp)
        default:
            return nil
        }
    }

    private func resetAccumulatorsLocked() {
        _samplesAbove90 = 0
        _totalSamples = 0
        _chargingTempSum = 0
        _chargingTempCount = 0
        _samplesHighRate = 0
        _samplesExtremeTemp = 0
        _startCycleCount = nil
        _currentCycleCount = 0
    }

    private func pruneOldScores() {
        // Keep last 90 days
        if _dailyScores.count > 90 {
            _dailyScores = Array(_dailyScores.suffix(90))
        }
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: Self.fileURL),
              let decoded = try? JSONDecoder().decode([DailyStressScore].self, from: data) else { return }
        _dailyScores = decoded
    }

    private func saveLocked() {
        let scores = _dailyScores
        saveQueue.async { [fileURL = Self.fileURL] in
            guard let data = try? JSONEncoder().encode(scores) else { return }
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
