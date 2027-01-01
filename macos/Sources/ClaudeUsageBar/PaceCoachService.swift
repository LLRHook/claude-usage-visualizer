import Foundation
#if canImport(Combine)
import Combine
#endif

enum PaceAdvisory: Equatable {
    case onTrack(remainingPercent: Double)
    case hitsLimit(hours: Int, minutes: Int)
    case slowDown
}

@MainActor
final class PaceCoachService {
    #if canImport(Combine)
    @Published var advisory: PaceAdvisory?
    #else
    var advisory: PaceAdvisory?
    #endif

    // Store only local clock boundaries. Recompute every rate from the current
    // readings so a late or revised sample can change the answer immediately.
    private struct LocalHour {
        let interval: DateInterval
        let number: Int
    }

    private var previousHours: [LocalHour] = []
    private var previousCalendar: Calendar?
    private var previousZone: String?

    func recalculate(
        history: UsageHistory,
        currentUtilization: Double?,
        resetDate: Date?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        guard let resetDate, resetDate > now,
              let currentUtilization, (0..<100).contains(currentUtilization) else {
            advisory = nil
            return
        }

        // Once five samples survive, earlier drops cannot change the regression.
        let dataPoints = history.window(.day30, now: now)
        let twoHoursAgo = now.addingTimeInterval(-2 * 3600)
        let threshold = currentUtilization / 100 + 0.20
        var recentPoints: [UsageDataPoint] = []
        for point in dataPoints.suffix(5).reversed() {
            guard point.timestamp >= twoHoursAgo, point.pct5h <= threshold else { break }
            recentPoints.append(point)
        }
        recentPoints.reverse()

        // Need at least 2 points
        guard recentPoints.count >= 2 else {
            advisory = nil
            return
        }

        // Linear regression on (time, utilization%)
        // t = seconds since first point, u = pct5h * 100
        let t0 = recentPoints[0].timestamp.timeIntervalSince1970
        let n = Double(recentPoints.count)

        var sumT: Double = 0
        var sumU: Double = 0
        var sumTU: Double = 0
        var sumTT: Double = 0

        for point in recentPoints {
            let t = point.timestamp.timeIntervalSince1970 - t0
            let u = point.pct5h * 100.0
            sumT += t
            sumU += u
            sumTU += t * u
            sumTT += t * t
        }

        let denominator = n * sumTT - sumT * sumT
        guard abs(denominator) > 1e-10 else {
            advisory = .onTrack(remainingPercent: 100.0 - currentUtilization)
            return
        }

        // slope = change in utilization% per second
        let slope = (n * sumTU - sumT * sumU) / denominator
        // Convert to percent per hour
        let velocity = slope * 3600.0

        let remaining = 100.0 - currentUtilization
        guard velocity.isFinite, velocity > 0 else {
            advisory = .onTrack(remainingPercent: remaining)
            return
        }

        // A window that resets first cannot run out at the projected time.
        let secondsToLimit = remaining / velocity * 3600
        guard secondsToLimit < resetDate.timeIntervalSince(now),
              secondsToLimit / 60 < Double(Int.max) else {
            advisory = .onTrack(remainingPercent: remaining)
            return
        }

        // Retain the occupied hours in chronological order. A second pass can
        // walk that list once, including both occurrences of an hour when the
        // clock goes back. Expired hours drop out with the history window.
        let zone = calendar.timeZone.identifier
        if previousCalendar != calendar || previousZone != zone {
            previousHours.removeAll()
            previousCalendar = calendar
            previousZone = zone
        }
        let currentHour = calendar.component(.hour, from: now)
        var retained: [LocalHour] = []
        retained.reserveCapacity(previousHours.count)
        var cursor = 0
        var hourRates: [Double] = []
        for (prev, curr) in zip(dataPoints, dataPoints.dropFirst()) {
            let du = (curr.pct5h - prev.pct5h) * 100
            let dt = curr.timestamp.timeIntervalSince(prev.timestamp)
            guard du > 0, dt > 0 else { continue }
            let time = prev.timestamp
            if time >= (retained.last?.interval.end ?? .distantPast) {
                while cursor < previousHours.count, previousHours[cursor].interval.end <= time {
                    cursor += 1
                }
                if cursor < previousHours.count, previousHours[cursor].interval.start <= time {
                    retained.append(previousHours[cursor])
                } else if let interval = calendar.dateInterval(of: .hour, for: time) {
                    retained.append(LocalHour(interval: interval, number: calendar.component(.hour, from: time)))
                }
            }
            guard let hour = retained.last, hour.number == currentHour,
                  curr.timestamp < hour.interval.end else { continue }
            hourRates.append(du / dt * 3600)
        }
        previousHours = retained

        // Check if we should issue a slowDown advisory
        if hourRates.count >= 3 {
            let sorted = hourRates.sorted()
            let median: Double
            if sorted.count % 2 == 0 {
                median = (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2.0
            } else {
                median = sorted[sorted.count / 2]
            }
            if median > 0 && velocity > 1.5 * median {
                advisory = .slowDown
                return
            }
        }

        let totalMinutes = Int(secondsToLimit / 60)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        advisory = .hitsLimit(hours: hours, minutes: minutes)
    }
}

#if canImport(Combine)
extension PaceCoachService: ObservableObject {}
#endif
