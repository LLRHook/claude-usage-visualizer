import XCTest
@testable import ClaudeUsageBar

final class SessionPaceTests: XCTestCase {
    func testMissingAndInvalidReadingsStayUnknown() {
        for input: Double? in [nil, -0.01, 100.01, .infinity, .nan] {
            let five = UsageBucket(utilization: input, resetsAt: nil)
            let seven = UsageBucket(utilization: 50, resetsAt: nil)
            let response = UsageResponse(fiveHour: five, sevenDay: seven,
                                         sevenDayOpus: nil, sevenDaySonnet: nil, extraUsage: nil)
            XCTAssertNil(five.measuredPercent)
            XCTAssertNil(response.historyPoint(at: Date()))
            XCTAssertNil(SessionPace(usedPercent: input, secondsToReset: 60))
        }
    }

    func testOnlyValidTimeSpansProduceTargets() {
        for seconds: Double in [0, -1, .nan, .infinity] {
            XCTAssertNil(SessionPace(usedPercent: 10, secondsToReset: seconds))
        }
        for minutes in [-1, 0, 1441] {
            XCTAssertNil(SessionPace(usedPercent: 20, secondsToReset: 900, minutes: minutes))
        }
    }

    func testWindowEndsBeforeSession() throws {
        let plan = try XCTUnwrap(SessionPace(usedPercent: 57.5, secondsToReset: 90))
        XCTAssertEqual(plan.availablePoints, 42.5)
        XCTAssertEqual(plan.allocatedPoints, 42.5)
        XCTAssertEqual(plan.seconds, 90)
        XCTAssertTrue(plan.reachesReset)
        XCTAssertEqual(plan.pointsLabel, "42.5")
    }

    func testWindowEndsExactlyAtSessionBoundary() throws {
        let plan = try XCTUnwrap(SessionPace(usedPercent: 0, secondsToReset: 3600))
        XCTAssertEqual(plan.allocatedPoints, 100)
        XCTAssertTrue(plan.reachesReset)
    }

    func testEachWindowHasItsOwnAllowance() throws {
        let short = try XCTUnwrap(SessionPace(usedPercent: 62.5, secondsToReset: 9000, minutes: 45))
        let long = try XCTUnwrap(SessionPace(usedPercent: 60, secondsToReset: 360000, minutes: 45))
        XCTAssertEqual(short.allocatedPoints, 11.25)
        XCTAssertEqual(long.allocatedPoints, 0.30, accuracy: 1e-10)
        XCTAssertFalse(short.reachesReset)
    }

    func testFullAndNearlyFullAreDifferent() {
        XCTAssertEqual(SessionPace(usedPercent: 100, secondsToReset: 7200)?.pointsLabel, "0")
        XCTAssertEqual(SessionPace(usedPercent: 99.9, secondsToReset: 604800)?.pointsLabel, "<0.01")
    }
}
