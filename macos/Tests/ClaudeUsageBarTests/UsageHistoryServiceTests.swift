import XCTest
@testable import ClaudeUsageBar

@MainActor
final class UsageHistoryServiceTests: XCTestCase {

    func testRecordPublishesOneRevisionPerReading() {
        let service = UsageHistoryService(inMemory: [])
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let point = UsageDataPoint(timestamp: timestamp, pct5h: 0.25, pct7d: 0.50)
        XCTAssertEqual(service.revision, 0)
        service.record(point)
        XCTAssertEqual(service.revision, 1)
        XCTAssertEqual(service.history.points.count, 1)
        XCTAssertEqual(service.history.points.first?.timestamp, timestamp)
        XCTAssertEqual(service.history.points.first?.pct5h, 0.25)
        XCTAssertEqual(service.history.points.first?.pct7d, 0.50)
    }

    func testRecordMaintainsTimeOrderAndStableTies() {
        let service = UsageHistoryService(inMemory: [])
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        service.record(UsageDataPoint(timestamp: now, pct5h: 0.30, pct7d: 0.40))
        service.record(UsageDataPoint(timestamp: now.addingTimeInterval(-60), pct5h: 0.10, pct7d: 0.20))
        service.record(UsageDataPoint(timestamp: now, pct5h: 0.50, pct7d: 0.60))

        XCTAssertEqual(service.revision, 3)
        XCTAssertEqual(service.history.points.map(\.pct5h), [0.10, 0.30, 0.50])
        XCTAssertEqual(service.history.points.map(\.pct7d), [0.20, 0.40, 0.60])
    }

    func testDenseWindowPreservesMeansAndLatestReading() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let old = UsageDataPoint(timestamp: now.addingTimeInterval(-3601), pct5h: 1, pct7d: 1)
        let first = UsageDataPoint(timestamp: now.addingTimeInterval(-3600), pct5h: 0, pct7d: 0)
        let repeated = UsageDataPoint(timestamp: now.addingTimeInterval(-10), pct5h: 0.25, pct7d: 0.5)
        let latest = UsageDataPoint(timestamp: now, pct5h: 0.75, pct7d: 0.25)
        let future = UsageDataPoint(timestamp: now.addingTimeInterval(1), pct5h: 0, pct7d: 0)
        let history = UsageHistory([old, first] + Array(repeating: repeated, count: 120) + [latest, future], now: now)
        let series = history.series(for: .hour1, now: now)
        XCTAssertEqual(series.points.count, 2)
        XCTAssertEqual(series.points.first?.id, first.id)
        XCTAssertEqual(series.latest?.pct5h, 0.75)
        let mean = try XCTUnwrap(series.points.last)
        XCTAssertEqual(mean.pct5h, 30.75 / 121, accuracy: 1e-10)
        XCTAssertEqual(mean.pct7d, 60.25 / 121, accuracy: 1e-10)
        XCTAssertEqual(mean.timestamp.timeIntervalSince(now), -1200.0 / 121, accuracy: 1e-6)
    }

    func testSparseWindowsPreserveUniformValuesAndOrder() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let samples = (0..<5).map { index in
            UsageDataPoint(timestamp: now.addingTimeInterval(Double(index - 4)), pct5h: 0.5, pct7d: 0.3)
        }
        let history = UsageHistory(Array(samples.reversed()), now: now)
        for range in TimeRange.allCases {
            let result = history.series(for: range, now: now).points
            XCTAssertEqual(result.map(\.timestamp), samples.map(\.timestamp))
            XCTAssertTrue(result.allSatisfy { $0.pct5h == 0.50 && $0.pct7d == 0.30 })
        }
    }

    // MARK: - series: bucket size math

    func testDownsamplingBucketSizeCalculation() {
        // Verify the bucket size formula: interval / targetPointCount
        // .hour1: 3600 / 120 = 30 seconds per bucket
        let bucketSize1h = TimeRange.hour1.interval / Double(TimeRange.hour1.targetPointCount)
        XCTAssertEqual(bucketSize1h, 30.0, accuracy: 0.01)

        // .hour6: 21600 / 180 = 120 seconds per bucket
        let bucketSize6h = TimeRange.hour6.interval / Double(TimeRange.hour6.targetPointCount)
        XCTAssertEqual(bucketSize6h, 120.0, accuracy: 0.01)

        // .day1: 86400 / 200 = 432 seconds per bucket
        let bucketSize1d = TimeRange.day1.interval / Double(TimeRange.day1.targetPointCount)
        XCTAssertEqual(bucketSize1d, 432.0, accuracy: 0.01)

        // .day7: 604800 / 200 = 3024 seconds per bucket
        let bucketSize7d = TimeRange.day7.interval / Double(TimeRange.day7.targetPointCount)
        XCTAssertEqual(bucketSize7d, 3024.0, accuracy: 0.01)

        // .day30: 2592000 / 200 = 12960 seconds (3.6 hours) per bucket
        let bucketSize30d = TimeRange.day30.interval / Double(TimeRange.day30.targetPointCount)
        XCTAssertEqual(bucketSize30d, 12960.0, accuracy: 0.01)
    }

    // MARK: - TimeRange properties

    func testTimeRangeIntervals() {
        XCTAssertEqual(TimeRange.hour1.interval, 3600, accuracy: 0.01)
        XCTAssertEqual(TimeRange.hour6.interval, 3600 * 6, accuracy: 0.01)
        XCTAssertEqual(TimeRange.day1.interval, 3600 * 24, accuracy: 0.01)
        XCTAssertEqual(TimeRange.day7.interval, 3600 * 24 * 7, accuracy: 0.01)
        XCTAssertEqual(TimeRange.day30.interval, 3600 * 24 * 30, accuracy: 0.01)
    }

    func testTimeRangeTargetPointCounts() {
        XCTAssertEqual(TimeRange.hour1.targetPointCount, 120)
        XCTAssertEqual(TimeRange.hour6.targetPointCount, 180)
        XCTAssertEqual(TimeRange.day1.targetPointCount, 200)
        XCTAssertEqual(TimeRange.day7.targetPointCount, 200)
        XCTAssertEqual(TimeRange.day30.targetPointCount, 200)
    }

    func testTimeRangeIdentity() {
        for range in TimeRange.allCases {
            XCTAssertEqual(range.id, range.rawValue)
        }
    }

    func testTimeRangeAllCasesCount() {
        XCTAssertEqual(TimeRange.allCases.count, 5)
    }

    func testTimeRangeRawValues() {
        XCTAssertEqual(TimeRange.hour1.rawValue, "1h")
        XCTAssertEqual(TimeRange.hour6.rawValue, "6h")
        XCTAssertEqual(TimeRange.day1.rawValue, "1d")
        XCTAssertEqual(TimeRange.day7.rawValue, "7d")
        XCTAssertEqual(TimeRange.day30.rawValue, "30d")
    }

    // MARK: - UsageDataPoint

    func testUsageDataPointIdentity() {
        let date = Date(timeIntervalSince1970: 1700000000)
        let point = UsageDataPoint(timestamp: date, pct5h: 0.50, pct7d: 0.30)
        XCTAssertEqual(point.id, date)
    }

    func testUsageDataPointCodable() throws {
        let original = UsageDataPoint(
            timestamp: Date(timeIntervalSince1970: 1700000000),
            pct5h: 0.42,
            pct7d: 0.78
        )
        let data = try JSONEncoder.iso8601Encoder.encode(original)
        let decoded = try JSONDecoder.iso8601Decoder.decode(UsageDataPoint.self, from: data)
        XCTAssertEqual(decoded.pct5h, original.pct5h, accuracy: 0.001)
        XCTAssertEqual(decoded.pct7d, original.pct7d, accuracy: 0.001)
        XCTAssertEqual(
            decoded.timestamp.timeIntervalSince1970,
            original.timestamp.timeIntervalSince1970,
            accuracy: 1.0
        )
    }
}
