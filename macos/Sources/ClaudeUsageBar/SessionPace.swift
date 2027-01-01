import Foundation

/// An even share of the remaining percentage points for one work block.
/// It ends at the first reset. This is an arithmetic target, not a forecast.
struct SessionPace: Equatable {
    let availablePoints: Double
    let allocatedPoints: Double
    let seconds: TimeInterval
    let reachesReset: Bool

    init?(usedPercent: Double?, secondsToReset: TimeInterval, minutes: Int = 60) {
        guard let usedPercent, (0...100).contains(usedPercent),
              secondsToReset.isFinite, secondsToReset > 0,
              (1...1440).contains(minutes) else { return nil }
        let duration = Double(minutes) * 60
        availablePoints = 100 - usedPercent
        reachesReset = secondsToReset <= duration
        seconds = min(duration, secondsToReset)
        allocatedPoints = reachesReset ? availablePoints : availablePoints * seconds / secondsToReset
    }

    var pointsLabel: String {
        if allocatedPoints == 0 { return "0" }
        if allocatedPoints < 0.01 { return "<0.01" }
        return String(format: allocatedPoints < 1 ? "%.2f" : "%.1f", allocatedPoints)
    }
}
