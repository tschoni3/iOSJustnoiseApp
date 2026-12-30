import XCTest
@testable import justnoiseradio

final class ProtectedTimeTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    private func home(_ history: [Session], now: Date, elapsed: TimeInterval = 0) -> TodayProtection {
        let intervals = TodayProtection.intervals(history, since: calendar.startOfDay(for: now), through: now)
        return TodayProtection(completed: intervals, elapsed: elapsed, now: now, calendar: calendar)
    }

    @MainActor
    func testOverlappingModesCountOnceForHomeTimelineAndBrightness() throws {
        let model = NFCViewModel()
        let ten = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10)))
        let first = Session(startDate: ten, duration: 3600, modeName: "Work")
        let second = Session(startDate: ten.addingTimeInterval(2700), duration: 3600, modeName: "Study")
        model.sessionHistory = [second, first]

        let day = try XCTUnwrap(model.generateMonthSummaries(for: ten, calendar: calendar).first)
        XCTAssertEqual(day.sessions, [first, second])
        XCTAssertEqual(day.totalFocus, 6300)
        XCTAssertEqual(day.dotLevel, .light)
        let noon = ten.addingTimeInterval(7200)
        XCTAssertEqual(home(model.sessionHistory, now: noon).seconds, day.totalFocus)
        XCTAssertEqual(home(model.sessionHistory, now: noon, elapsed: 1800).seconds, 7200)
        XCTAssertEqual(model.sessionHistory, [second, first])
    }

    @MainActor
    func testOverlapAtNewYearKeepsBothDetailRowsAndRespectsGaps() throws {
        let model = NFCViewModel()
        let midnight = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 1, day: 1)))
        let work = Session(startDate: midnight.addingTimeInterval(-1800), duration: 3600, modeName: "Work")
        let study = Session(startDate: midnight.addingTimeInterval(-900), duration: 3600, modeName: "Study")
        let separate = Session(startDate: midnight.addingTimeInterval(3600), duration: 600, modeName: "Read")
        let original = [study, separate, work]
        model.sessionHistory = original

        let december = try XCTUnwrap(model.generateMonthSummaries(for: work.startDate, calendar: calendar).last)
        let january = try XCTUnwrap(model.generateMonthSummaries(for: midnight, calendar: calendar).first)
        XCTAssertEqual(december.totalFocus, 1800)
        XCTAssertEqual(january.totalFocus, 3300)
        XCTAssertEqual(december.sessions.map(\.id), [work.id, study.id])
        XCTAssertEqual(january.sessions.map(\.duration).sorted(), [600, 1800, 2700])
        XCTAssertEqual(model.generateYearSummaries(now: work.startDate, calendar: calendar).last, december)
        XCTAssertEqual(model.generateYearSummaries(now: midnight, calendar: calendar).first, january)
        XCTAssertEqual(home(original, now: midnight.addingTimeInterval(7200)).seconds, january.totalFocus)
        XCTAssertEqual(ProtectedTime.durations(original), [4500, 600])
        XCTAssertEqual(model.sessionHistory, original)
    }

    @MainActor
    func testDuplicateAndNestedSessionsDoNotCreateAStreak() throws {
        let model = NFCViewModel()
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 1, day: 1)))
        let now = start.addingTimeInterval(3600)
        model.sessionHistory = [
            Session(startDate: start, duration: 360),
            Session(startDate: start, duration: 360),
            Session(startDate: start.addingTimeInterval(60), duration: 120)
        ]
        XCTAssertEqual(model.timelineStreak(for: start, now: now, calendar: calendar), 0)
        XCTAssertEqual(ProtectedTime.durations(model.sessionHistory), [360])
        model.sessionHistory.append(Session(startDate: start.addingTimeInterval(360), duration: 240))
        XCTAssertEqual(model.timelineStreak(for: start, now: now, calendar: calendar), 1)
        XCTAssertEqual(ProtectedTime.durations(model.sessionHistory), [600])
        XCTAssertEqual(model.sessionHistory.count, 4)
    }

    @MainActor
    func testRepeatedClockHourOnlyMergesActualOverlap() throws {
        let model = NFCViewModel()
        let midnight = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 10, day: 27)))
        // Berlin has two local 02:00 hours on this date.
        let first = midnight.addingTimeInterval(7200)
        let second = first.addingTimeInterval(3600)
        model.sessionHistory = [
            Session(startDate: first, duration: 1200),
            Session(startDate: first.addingTimeInterval(600), duration: 1200),
            Session(startDate: second, duration: 1200)
        ]
        let days = model.generateMonthSummaries(for: midnight, calendar: calendar)
        let day = try XCTUnwrap(days.first { $0.date == midnight })
        XCTAssertEqual(day.totalFocus, 3000)
        XCTAssertEqual(home(model.sessionHistory, now: second.addingTimeInterval(3600)).seconds, day.totalFocus)
    }

    @MainActor
    func testDailyCutoffPrecedesUnionButAllTimeIncludesShortSessions() throws {
        let model = NFCViewModel()
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 1, day: 1)))
        model.sessionHistory = [0.0, 15.0, 30.0].map { Session(startDate: start.addingTimeInterval($0), duration: 30) }
        XCTAssertEqual(home(model.sessionHistory, now: start.addingTimeInterval(600)).seconds, 0)
        XCTAssertEqual(model.generateMonthSummaries(for: start, calendar: calendar).first?.totalFocus, 0)
        let totals = PortableHistoryRules.summarize(durationsSeconds: ProtectedTime.durations(model.sessionHistory))
        XCTAssertEqual(totals.totalSeconds, 60)
        XCTAssertEqual(totals.protectedAttentionLabel, "1m")
        XCTAssertEqual(model.sessionHistory.count, 3)
    }
}
