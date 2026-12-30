import XCTest
@testable import justnoiseradio

final class ActiveSessionTodayTests: XCTestCase {
    private var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return result
    }

    private func today(_ history: [Session], elapsed: TimeInterval, now: Date) -> TodayProtection {
        let intervals = TodayProtection.intervals(history, since: calendar.startOfDay(for: now), through: now)
        return TodayProtection(completed: intervals, elapsed: elapsed, now: now, calendar: calendar)
    }

    func testCompletedSliceCutoffAndLiveSubminute() {
        let midnight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 29))!
        let now = midnight.addingTimeInterval(3600)
        let previousNight = midnight.addingTimeInterval(-120)
        let short = Session(startDate: previousNight, duration: 179)
        let minute = Session(startDate: previousNight, duration: 180)
        let first = today([short], elapsed: 12, now: now)
        XCTAssertEqual(first.seconds, 12)
        XCTAssertEqual(first.durationLabel, "<1m")
        XCTAssertEqual(first.ticks.count, 49)
        XCTAssertEqual(first.ticks[0], .empty)
        XCTAssertEqual(first.ticks[1], .live)
        XCTAssertEqual(first.ticks[2], .current)
        let second = today([minute], elapsed: 12, now: now)
        XCTAssertEqual(second.seconds, 72)
        XCTAssertEqual(second.durationLabel, "1m")
        XCTAssertEqual(second.ticks[0], .completed)
    }

    func testDuplicateAndOverlappingIntervalsCountOnceIncludingCurrentSession() {
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12))!
        let earlier = Session(startDate: now.addingTimeInterval(-7200), duration: 3600)
        let later = Session(startDate: now.addingTimeInterval(-4500), duration: 3600)
        let summary = today([later, earlier, earlier], elapsed: 1800, now: now)
        XCTAssertEqual(summary.seconds, 7200)
        XCTAssertEqual(summary.durationLabel, "2h")
        XCTAssertEqual(Array(summary.ticks[20...24]), [.completed, .completed, .completed, .live, .current])
    }

    func testNoFutureTimeOrInvalidDurations() {
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 23, minute: 55))!
        let history = [Session(startDate: now, duration: 3600),
                       Session(startDate: now.addingTimeInterval(-300), duration: .infinity),
                       Session(startDate: now.addingTimeInterval(-600), duration: -200)]
        let summary = today(history, elapsed: .nan, now: now)
        XCTAssertEqual(summary.seconds, 0)
        XCTAssertEqual(summary.durationLabel, "0m")
        XCTAssertEqual(summary.ticks[48], .current)
    }

    func testOvernightLiveSessionUsesLocalMidnightAcrossClockChanges() {
        let spring = calendar.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 4))!
        let autumn = calendar.date(from: DateComponents(year: 2026, month: 10, day: 25, hour: 4))!
        let shortDay = today([], elapsed: 86400, now: spring)
        let longDay = today([], elapsed: 86400, now: autumn)
        XCTAssertEqual(shortDay.seconds, 3 * 3600)
        XCTAssertEqual(longDay.seconds, 5 * 3600)
        XCTAssertEqual(shortDay.ticks[4], .empty)
        XCTAssertEqual(longDay.ticks[4], .live)
        XCTAssertEqual(shortDay.ticks[8], .current)
        XCTAssertEqual(longDay.ticks[8], .current)
    }
}
