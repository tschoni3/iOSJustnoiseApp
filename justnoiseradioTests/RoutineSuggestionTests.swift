import Foundation
import XCTest
@testable import justnoiseradio

final class RoutineSuggestionTests: XCTestCase {
    private let mode = UUID()

    private func instant(_ timestamp: String) -> Date {
        ISO8601DateFormatter().date(from: timestamp)!
    }

    private func session(_ timestamp: String, duration: TimeInterval = 1200,
                         name: String = "Work", eligible: Bool? = true) -> Session {
        Session(startDate: instant(timestamp), duration: duration, modeName: name,
                modeID: mode, eligibleForRoutine: eligible)
    }

    private func match(_ current: Session, _ history: [Session],
                       now: Date? = nil, zone: String = "UTC") -> RoutineSuggestion? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return RoutineSuggestion.match(current: current, history: history,
                                       now: now ?? current.startDate.addingTimeInterval(current.duration),
                                       calendar: calendar)
    }

    func testCountsDistinctDatesIncludingCurrentAndUsesUnroundedStartForBothBoundaries() {
        let current = session("2027-01-07T22:33:59Z", name: "Renamed")
        let first = session("2027-01-01T22:03:00Z")
        let second = session("2027-01-04T23:03:00Z")
        let expected = RoutineSuggestion(time: instant("2027-01-08T22:30:00Z"), days: 3)
        XCTAssertEqual(match(current, [first, second]), expected)
        XCTAssertEqual(match(current, [second, current, first, second, current]), expected)
        XCTAssertEqual(match(current, [second, first, session("2027-01-05T22:40:00Z")])?.days, 4)
    }

    func testTwoDatesAreInsufficientEvenWithDuplicatesAndNearbyOutliers() {
        let current = session("2027-01-07T22:33:00Z")
        let history = [
            session("2027-01-06T22:30:00Z"),
            session("2027-01-06T22:55:00Z"),
            session("2026-12-31T22:33:00Z"), // Seventh day before start.
            session("2027-01-04T22:02:00Z"),
            session("2027-01-05T23:04:00Z"),
            session("2027-01-08T22:33:00Z")
        ]
        XCTAssertNil(match(current, history))
    }

    func testRejectsUntrustedModesAndIneligibleStartsAsEitherAnchorOrHistory() {
        let first = session("2027-01-01T22:30:00Z")
        let second = session("2027-01-02T22:30:00Z")
        let third = session("2027-01-03T22:30:00Z")
        let last = session("2027-01-04T22:30:00Z")
        let excluded = [
            Session(startDate: third.startDate, duration: 1200, modeName: "Work"),
            Session(startDate: third.startDate, duration: 1200, modeName: "Work",
                    modeID: UUID(), eligibleForRoutine: true),
            Session(startDate: third.startDate, duration: 1200, eligibleForRoutine: true),
            session("2027-01-03T22:30:00Z", eligible: nil),
            session("2027-01-03T22:30:00Z", eligible: false)
        ]
        XCTAssertNil(match(last, [first] + excluded))
        for item in excluded {
            XCTAssertNil(match(item, [first, second]))
        }
    }

    func testRejectsInvalidDurationsAndUnfinishedOrStaleCompletions() {
        let history = [session("2027-01-01T22:33:00Z"), session("2027-01-02T22:33:00Z")]
        let current = session("2027-01-04T22:33:00Z")
        let end = current.startDate.addingTimeInterval(current.duration)
        XCTAssertNil(match(current, history, now: end.addingTimeInterval(-1)))
        XCTAssertNil(match(current, history, now: end.addingTimeInterval(86_400)))
        for duration: TimeInterval in [-1, 1199.99, 86_400, .nan, .infinity] {
            let invalid = session("2027-01-03T22:33:00Z", duration: duration)
            XCTAssertNil(match(invalid, history, now: end))
            XCTAssertNil(match(current, [history[0], invalid]))
        }
        XCTAssertNotNil(match(current, [history[0], session("2027-01-03T22:33:00Z", duration: 86_399)]))
    }

    func testOvernightUsesLocalStartDatesAndTomorrowRelativeToCompletion() {
        // Berlin starts at 23:29 on Jan 1, 00:29 on Jan 3 and 23:59 on Jan 7.
        // The last session ends on Jan 8. Both prior days are exactly 30 minutes away.
        let history = [session("2027-01-01T22:29:00Z"), session("2027-01-02T23:29:00Z")]
        let current = session("2027-01-07T22:59:00Z")
        XCTAssertEqual(match(current, history, zone: "Europe/Berlin"),
                       RoutineSuggestion(time: instant("2027-01-09T22:55:00Z"), days: 3))
    }

    func testDSTGapPreservesClockAndOverlapUsesFirstOccurrence() {
        let spring = [session("2026-03-26T01:30:00Z"), session("2026-03-27T01:30:00Z")]
        let fall = [session("2026-10-22T00:30:00Z"), session("2026-10-23T00:30:00Z")]
        XCTAssertEqual(match(session("2026-03-28T01:30:00Z"), spring, zone: "Europe/Berlin")?.time,
                       instant("2026-03-30T00:30:00Z"))
        XCTAssertEqual(match(session("2026-10-24T00:30:00Z"), fall, zone: "Europe/Berlin")?.time,
                       instant("2026-10-25T00:30:00Z"))
    }

    func testStartTimesStayLocalAcrossOffsetChangeIncludingMidnight() {
        let history = [session("2026-03-27T23:01:00Z"), session("2026-03-28T23:01:00Z")]
        let current = session("2026-03-29T22:01:00Z")
        XCTAssertEqual(match(current, history, zone: "Europe/Berlin")?.time,
                       instant("2026-03-30T22:00:00Z"))
    }
}
