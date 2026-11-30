import Foundation

/// Average CPU use of processes over a sliding window, from cumulative CPU times.
///
/// A process tree's cumulative CPU time can drop (a child exits without being
/// waited for), so only increases count. A process ID that shows up again after
/// `forget(except:)` starts over.
public struct ActivityTracker: Sendable {
    public let window: TimeInterval

    private struct Entry: Sendable {
        var lastCPU: TimeInterval
        var accumulated: TimeInterval = 0
        var samples: [(time: TimeInterval, accumulated: TimeInterval)]
    }

    private var entries: [Int32: Entry] = [:]

    public init(window: TimeInterval = 60) {
        self.window = window
    }

    /// Records the cumulative CPU seconds of `id` at `time` (seconds, any monotonic clock).
    public mutating func record(_ id: Int32, time: TimeInterval, cpu: TimeInterval) {
        guard var entry = entries[id] else {
            entries[id] = Entry(lastCPU: cpu, samples: [(time, 0)])
            return
        }
        entry.accumulated += max(0, cpu - entry.lastCPU)
        entry.lastCPU = cpu
        entry.samples.append((time, entry.accumulated))
        // Keep the newest sample at or before the window's start, so the average spans the whole window.
        while entry.samples.count > 2, time - entry.samples[1].time >= window {
            entry.samples.removeFirst()
        }
        entries[id] = entry
    }

    /// Average CPU use of `id` in percent of one core, or nil before there are two samples.
    public func averagePercent(_ id: Int32) -> Double? {
        guard let samples = entries[id]?.samples, let first = samples.first, let last = samples.last,
              last.time > first.time else { return nil }
        return (last.accumulated - first.accumulated) / (last.time - first.time) * 100
    }

    /// Drops every process not in `ids`, so finished processes don't pile up.
    public mutating func forget(except ids: Set<Int32>) {
        entries = entries.filter { ids.contains($0.key) }
    }
}
