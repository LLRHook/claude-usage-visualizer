import Foundation

/// Chronological samples. A slice lets normal rolling expiry advance the start
/// without shifting the remaining month of samples on every poll.
struct UsageHistory {
    private(set) var points: ArraySlice<UsageDataPoint>

    init(_ samples: [UsageDataPoint] = [], now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-TimeRange.day30.interval)
        var retained = samples.filter { $0.timestamp >= cutoff }
        if zip(retained, retained.dropFirst()).contains(where: { $0.0.timestamp > $0.1.timestamp }) {
            retained.sort { $0.timestamp < $1.timestamp }
        }
        points = retained[...]
    }

    mutating func record(_ point: UsageDataPoint) {
        let cutoff = point.timestamp.addingTimeInterval(-TimeRange.day30.interval)
        while let first = points.first, first.timestamp < cutoff {
            points.removeFirst()
        }
        // Periodically release the expired prefix, including after a long sleep.
        if points.startIndex >= max(points.count, 256) {
            points = Array(points)[...]
        }
        if let last = points.last, last.timestamp > point.timestamp {
            // Clock moved backwards. Keep later samples but hide them until due.
            let index = points.partitionIndex { $0.timestamp > point.timestamp }
            points.insert(point, at: index)
        } else {
            points.append(point)
        }
    }

    func window(_ range: TimeRange, now: Date) -> ArraySlice<UsageDataPoint> {
        let cutoff = now.addingTimeInterval(-range.interval)
        let start = points.partitionIndex { $0.timestamp >= cutoff }
        let end = points.partitionIndex { $0.timestamp > now }
        return points[start..<end]
    }

    func series(for range: TimeRange, now: Date = Date()) -> UsageSeries {
        let visible = window(range, now: now)
        let limit = range.targetPointCount
        guard visible.count > limit else {
            return UsageSeries(points: Array(visible), latest: visible.last)
        }

        let start = now.addingTimeInterval(-range.interval)
        let width = range.interval / Double(limit)
        var result: [UsageDataPoint] = []
        result.reserveCapacity(limit)
        var bucket = Bucket()
        var index = 0

        for point in visible {
            let offset = point.timestamp.timeIntervalSince(start)
            // The right endpoint belongs to the final bucket.
            let next = min(Int(offset / width), limit - 1)
            if next != index {
                if let mean = bucket.mean(from: start) { result.append(mean) }
                bucket = Bucket()
                index = next
            }
            bucket.count += 1
            bucket.seconds += offset
            bucket.fiveHour += point.pct5h
            bucket.sevenDay += point.pct7d
        }
        if let mean = bucket.mean(from: start) { result.append(mean) }
        return UsageSeries(points: result, latest: visible.last)
    }

    private struct Bucket {
        var count = 0
        var seconds = 0.0
        var fiveHour = 0.0
        var sevenDay = 0.0

        func mean(from start: Date) -> UsageDataPoint? {
            guard count > 0 else { return nil }
            let n = Double(count)
            return UsageDataPoint(
                timestamp: start.addingTimeInterval(seconds / n),
                pct5h: fiveHour / n, pct7d: sevenDay / n
            )
        }
    }
}

struct UsageSeries {
    let points: [UsageDataPoint]
    /// The latest actual reading can differ substantially from the last mean.
    let latest: UsageDataPoint?

    func nearest(to date: Date) -> UsageDataPoint? {
        // Several readings may share a second after an ISO-8601 round trip.
        if let latest, date >= latest.timestamp { return latest }
        let right = points.partitionIndex { $0.timestamp >= date }
        guard right > 0 else { return points.first }
        // The last raw reading is also plotted as a dot beyond the final mean.
        if right == points.count {
            guard let last = points.last, let latest else { return points.last }
            return date.timeIntervalSince(last.timestamp) <= latest.timestamp.timeIntervalSince(date)
                ? last : latest
        }
        let earlier = points[right - 1]
        let later = points[right]
        return date.timeIntervalSince(earlier.timestamp) <= later.timestamp.timeIntervalSince(date)
            ? earlier : later
    }
}

private extension RandomAccessCollection where Element == UsageDataPoint, Index == Int {
    /// First index satisfying a monotonic predicate, or endIndex.
    func partitionIndex(where matches: (Element) -> Bool) -> Int {
        var low = startIndex
        var high = endIndex
        while low < high {
            let mid = low + (high - low) / 2
            if matches(self[mid]) {
                high = mid
            } else {
                low = mid + 1
            }
        }
        return low
    }
}
