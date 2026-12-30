import Foundation
import BatteryKit

/// One reading for the Overview charts.
public struct LiveSample: Codable, Sendable, Equatable {
    public let date: Date
    public let percent: Int
    public let temperature: Double
    /// System draw in watts, when it could be measured (nil on the adapter
    /// without an SMC reading — an unknown draw is not 0 W).
    public let watts: Double?

    public init(date: Date, percent: Int, temperature: Double, watts: Double?) {
        self.date = date
        self.percent = percent
        self.temperature = temperature
        self.watts = watts
    }
}

/// The last 24 hours of battery level, temperature and power, at most one
/// sample a minute, kept on disk so the charts survive a relaunch.
public final class LiveHistory: @unchecked Sendable {

    public static let shared = LiveHistory(fileURL:
        SharedContainer.sharedDirectory.appendingPathComponent("live-history.json"))

    public static let window: TimeInterval = 24 * 3600
    public static let minimumSpacing: TimeInterval = 60

    private var samples: [LiveSample] = []
    private var unsavedCount = 0
    private let lock = NSLock()
    private let fileURL: URL?

    /// `fileURL` nil keeps the history in memory only (tests).
    public init(fileURL: URL?) {
        self.fileURL = fileURL
        load()
    }

    /// Adds a sample unless the last one is under a minute old.
    @discardableResult
    public func record(_ sample: LiveSample) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let last = samples.last, sample.date.timeIntervalSince(last.date) < Self.minimumSpacing {
            return false
        }
        samples.append(sample)
        let cutoff = sample.date.addingTimeInterval(-Self.window)
        if let firstKept = samples.firstIndex(where: { $0.date >= cutoff }), firstKept > 0 {
            samples.removeFirst(firstKept)
        }
        // Write every other sample (≈2 min): a relaunch loses at most one.
        unsavedCount += 1
        if unsavedCount >= 2 {
            unsavedCount = 0
            save()
        }
        return true
    }

    @discardableResult
    public func record(status: BatteryStatus, watts: Double?, at date: Date = Date()) -> Bool {
        record(LiveSample(date: date, percent: status.currentPercent,
                          temperature: status.temperature, watts: watts))
    }

    /// Samples from the last `interval` seconds, oldest first.
    public func samples(within interval: TimeInterval = LiveHistory.window, now: Date = Date()) -> [LiveSample] {
        lock.lock()
        defer { lock.unlock() }
        let cutoff = now.addingTimeInterval(-interval)
        return samples.filter { $0.date >= cutoff }
    }

    /// Queue the latest samples and wait until they are on disk.
    public func flush() {
        lock.lock()
        save()
        lock.unlock()
        writeQueue.sync {}
    }

    // MARK: - Persistence (caller holds the lock, or init)

    private func load() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([LiveSample].self, from: data) else { return }
        let cutoff = Date().addingTimeInterval(-Self.window)
        samples = decoded.filter { $0.date >= cutoff }
    }

    /// Encoded here, written on `writeQueue`: record() runs on the main
    /// thread, and opening a file in the app-group container can block until
    /// the user answers macOS's "access data from other apps" prompt.
    private func save() {
        guard let fileURL, let data = try? JSONEncoder().encode(samples) else { return }
        writeQueue.async {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private let writeQueue = DispatchQueue(label: "tw.wattly.live-history.write", qos: .utility)
}
