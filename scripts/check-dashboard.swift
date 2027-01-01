import Foundation

// Compiled with only the dashboard models and coach. No application host,
// persistent store, user defaults, notification center or network service.
@main
struct DashboardChecks {
    static let now = Date(timeIntervalSince1970: 1_728_002_700) // 00:45 UTC

    static func point(_ seconds: Double, _ five: Double, _ seven: Double = 0.1) -> UsageDataPoint {
        UsageDataPoint(timestamp: now.addingTimeInterval(seconds), pct5h: five, pct7d: seven)
    }

    static func checkWindows() {
        var history = UsageHistory([
            point(1, 0.9), point(0, 0.3), point(-3600, 0.2), point(-3601, 0.1),
            point(-TimeRange.day30.interval - 1, 0.5)
        ], now: now)
        precondition(history.points.count == 4)
        history.record(point(0, 0.4)) // clock rollback, duplicate timestamp
        let visible = history.series(for: .hour1, now: now)
        precondition(visible.points.map(\.pct5h) == [0.2, 0.3, 0.4])
        precondition(visible.nearest(to: now.addingTimeInterval(-1800))?.pct5h == 0.2)
        precondition(visible.nearest(to: now)?.pct5h == 0.4)
        precondition(history.window(.hour1, now: now.addingTimeInterval(1)).count == 3)
        history.record(point(TimeRange.day30.interval, 0.6))
        precondition(history.points.map(\.pct5h) == [0.3, 0.4, 0.9, 0.6])
        precondition(history.series(for: .hour1, now: now.addingTimeInterval(3601)).points.count == 1)
        precondition(history.series(for: .hour1, now: now.addingTimeInterval(3602)).points.isEmpty)

        // Roll through several compactions with a non-zero slice start index.
        var rolling = UsageHistory([], now: now)
        for day in 0...600 {
            rolling.record(point(Double(day) * 86400, 0.25))
        }
        let end = now.addingTimeInterval(600 * 86400)
        precondition(rolling.points.count == 31)
        precondition(rolling.series(for: .day7, now: end).points.count == 8)
    }

    static func checkAggregation() {
        for range in TimeRange.allCases {
            let limit = range.targetPointCount
            let width = range.interval / Double(limit)
            var samples = (0..<limit).map { i in
                point(Double(i) * width - range.interval, 0.2, 0.8)
            }
            let sparse = UsageHistory(samples, now: now).series(for: range, now: now)
            precondition(sparse.points.map(\.timestamp) == samples.map(\.timestamp))

            samples.append(point(0, 0.8, 0.2))
            let series = UsageHistory(Array(samples.reversed()), now: now).series(for: range, now: now)
            precondition(series.points.count == limit)
            let last = series.points[limit - 1]
            precondition(abs(last.pct5h - 0.5) < 1e-10 && abs(last.pct7d - 0.5) < 1e-10)
            precondition(last.timestamp == now.addingTimeInterval(-width / 2))
            precondition(series.latest?.pct5h == 0.8 && series.nearest(to: now)?.pct5h == 0.8)

            let burst = Array(repeating: point(-5, 0.3), count: limit) + [point(-range.interval, 0.1)]
            let gapped = UsageHistory(burst, now: now).series(for: range, now: now)
            precondition(gapped.points.count == 2)
        }

        let month = (0...8640).map { point(Double($0 - 8640) * 300, Double($0 % 60) / 60) }
        let history = UsageHistory(month, now: now)
        let short = history.series(for: .hour1, now: now)
        let long = history.series(for: .day30, now: now)
        precondition(short.points.count == 13 && long.points.count == 200)
        for i in 0...120 {
            let date = now.addingTimeInterval(-Double(i) * 21600)
            let closest = (long.points + [month[8640]]).min {
                abs($0.timestamp.timeIntervalSince(date)) < abs($1.timestamp.timeIntervalSince(date))
            }
            precondition(long.nearest(to: date)?.id == closest?.id)
        }
    }

    @MainActor
    static func checkPace() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let coach = PaceCoachService()
        let recent = [point(-1800, 0.5), point(0, 0.6)]
        @MainActor func advice(_ samples: [UsageDataPoint], reset: Double) -> PaceAdvisory? {
            coach.recalculate(
                history: UsageHistory(samples, now: now), currentUtilization: 60,
                resetDate: now.addingTimeInterval(reset), now: now, calendar: utc
            )
            return coach.advisory
        }
        precondition(advice(recent, reset: 7200) == .onTrack(remainingPercent: 40))
        precondition(advice(recent + [point(1, 0.99)], reset: 7300) == .hitsLimit(hours: 2, minutes: 0))
        precondition(advice([point(-60, 0.95), point(0, 0.6)], reset: 7300) == nil)

        // Same hour of day across days must not manufacture a low baseline.
        let isolated = (1...4).map { point(-Double($0) * 86400, 0.5 - Double($0) / 10) }
        precondition(advice(isolated + recent, reset: 7300) == .hitsLimit(hours: 2, minutes: 0))
        let pairs = isolated.flatMap { sample in
            [sample, point(sample.timestamp.timeIntervalSince(now) + 600, sample.pct5h + 0.01)]
        }
        precondition(advice(pairs + recent, reset: 7300) == .slowDown)
    }

    static func checkEvenPace() {
        let normal = SessionPace(usedPercent: 62.5, secondsToReset: 9000)!
        precondition(normal.allocatedPoints == 15 && !normal.reachesReset)
        let short = SessionPace(usedPercent: 75, secondsToReset: 900)!
        precondition(short.allocatedPoints == 25 && short.reachesReset)
        precondition(SessionPace(usedPercent: 100, secondsToReset: 3600)?.allocatedPoints == 0)
        precondition(SessionPace(usedPercent: nil, secondsToReset: 3600) == nil)
        precondition(SessionPace(usedPercent: 0, secondsToReset: 0) == nil)
        precondition(UsageBucket(utilization: 101, resetsAt: nil).measuredPercent == nil)
        precondition(UsageBucket(utilization: 0, resetsAt: nil).measuredPercent == 0)
    }

    @MainActor
    static func checkClockChanges() {
        let coach = PaceCoachService()
        var cal = Calendar(identifier: .gregorian)
        let hours = (0..<768).map { i in
            point(Double(i - 768) * 3600, 0.12, 0.7)
        }
        let earlier = hours.flatMap { sample in
            [sample, point(sample.timestamp.timeIntervalSince(now) + 600, 0.13, 0.7)]
        }
        let recent = [point(-900, 0.45), point(-600, 0.50), point(-300, 0.55), point(0, 0.60)]
        for zone in ["UTC", "Australia/Lord_Howe", "America/New_York", "Asia/Kathmandu", "UTC"] {
            cal.timeZone = TimeZone(identifier: zone)!
            for rows in [earlier + recent, recent, Array(earlier.dropFirst(10)) + recent] {
                let history = UsageHistory(rows, now: now)
                let reference = PaceCoachService()
                for service in [coach, reference] {
                    service.recalculate(
                        history: history, currentUtilization: 60,
                        resetDate: now.addingTimeInterval(7300), now: now, calendar: cal
                    )
                }
                precondition(coach.advisory != nil && coach.advisory == reference.advisory)
            }
        }
        coach.recalculate(
            history: UsageHistory(recent, now: now), currentUtilization: 100,
            resetDate: now.addingTimeInterval(7300), now: now, calendar: cal
        )
        precondition(coach.advisory == nil)
    }

    @MainActor
    static func main() throws {
        let decoder = JSONDecoder()
        let missing = Data(#"{"five_hour":{},"seven_day":{"utilization":90}}"#.utf8)
        let zero = Data(#"{"five_hour":{"utilization":0},"seven_day":{"utilization":90}}"#.utf8)
        let partial = try decoder.decode(UsageResponse.self, from: missing)
        let complete = try decoder.decode(UsageResponse.self, from: zero)
        precondition(partial.measurements == nil && partial.historyPoint(at: now) == nil)
        let missingWeek = Data(#"{"five_hour":{"utilization":80},"seven_day":{}}"#.utf8)
        let noWeek = try decoder.decode(UsageResponse.self, from: missingWeek)
        precondition(noWeek.measurements == nil && noWeek.historyPoint(at: now) == nil)
        precondition(complete.historyPoint(at: now)?.pct5h == 0)
        precondition(complete.historyPoint(at: now)?.pct7d == 0.9)
        checkWindows()
        checkAggregation()
        checkPace()
        checkEvenPace()
        checkClockChanges()
        print("PASS dashboard checks: synthetic windows, aggregation, hover, responses, pacing, reset boundaries and clock changes")
    }
}
