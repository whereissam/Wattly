import Foundation

/// Collects and persists completed battery benchmark results for the Benchmark
/// view. Entirely local — no network, no helper.
public final class BenchmarkLog: @unchecked Sendable {

    public static let shared = BenchmarkLog()

    private static let retained = 50

    private var results: [BenchmarkResult] = []
    private let lock = NSLock()

    private static let fileURL: URL =
        SharedContainer.sharedDirectory.appendingPathComponent("benchmark-results.json")

    private init() {
        load()
    }

    /// Persist a finished benchmark result.
    public func add(_ result: BenchmarkResult) {
        lock.lock()
        results.append(result)
        if results.count > Self.retained {
            results = Array(results.suffix(Self.retained))
        }
        save()
        lock.unlock()
    }

    /// Most recent results, newest first.
    public func recentResults(count: Int = 20) -> [BenchmarkResult] {
        lock.lock()
        defer { lock.unlock() }
        return Array(results.suffix(count).reversed())
    }

    /// All recorded results (oldest first), for export.
    public var allResults: [BenchmarkResult] {
        lock.lock()
        defer { lock.unlock() }
        return results
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: Self.fileURL),
              let decoded = try? JSONDecoder().decode([BenchmarkResult].self, from: data) else { return }
        results = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(results) {
            try? data.write(to: Self.fileURL, options: .atomic)
        }
    }
}
