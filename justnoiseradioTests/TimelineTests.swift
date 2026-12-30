import XCTest
@testable import justnoiseradio

final class TimelineTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    private func localDate(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)))
    }

    @MainActor
    func testSessionAcrossMonthBoundaryKeepsItsIdentityAndAllTimeTotal() throws {
        let model = NFCViewModel()
        let midnight = try localDate(2024, 3, 1)
        let session = Session(startDate: midnight.addingTimeInterval(-3600), duration: 5400, modeName: "Work")
        model.sessionHistory = [session]
        let feb = model.generateMonthSummaries(for: session.startDate, calendar: calendar)
        let mar = model.generateMonthSummaries(for: midnight, calendar: calendar)
        let year = model.generateYearSummaries(now: midnight, calendar: calendar)
        XCTAssertEqual(feb.count, 29)
        XCTAssertEqual(feb.last?.date, try localDate(2024, 2, 29))
        XCTAssertEqual(feb.last?.totalFocus, 3600)
        XCTAssertEqual(feb.last?.sessions.first?.id, session.id)
        XCTAssertEqual(mar.count, 31)
        XCTAssertEqual(mar.first?.totalFocus, 1800)
        XCTAssertEqual(mar.first?.sessions, [Session(id: session.id, startDate: midnight, duration: 1800, modeName: "Work")])
        XCTAssertEqual(year.count, 366)
        XCTAssertEqual(year.filter { $0.totalFocus > 0 }, [try XCTUnwrap(feb.last), try XCTUnwrap(mar.first)])
        XCTAssertEqual(model.sessionHistory, [session])
        let summary = PortableHistoryRules.summarize(durationsSeconds: model.sessionHistory.map(\.duration))
        XCTAssertEqual(summary.zapCount, 1)
        XCTAssertEqual(summary.protectedAttentionLabel, "1h 30m")
    }

    @MainActor
    func testMonthAndYearSummariesUseActualLocalDayLengthAcrossDST() throws {
        let model = NFCViewModel()
        for (month, day, hours) in [(3, 31, 23), (10, 27, 25)] {
            let start = try localDate(2024, month, day)
            let next = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: start))
            let duration = TimeInterval(hours * 3600)
            model.sessionHistory = [Session(startDate: start, duration: duration + 120)]
            let today = try XCTUnwrap(model.generateMonthSummaries(for: start, calendar: calendar).first { $0.date == start })
            let tomorrow = try XCTUnwrap(model.generateMonthSummaries(for: next, calendar: calendar).first { $0.date == next })
            XCTAssertEqual(today.totalFocus, duration)
            XCTAssertEqual(today.dotLevel, .dense)
            XCTAssertEqual(tomorrow.totalFocus, 120)
            XCTAssertEqual(tomorrow.sessions.first?.startDate, next)
            let year = model.generateYearSummaries(now: start, calendar: calendar)
            XCTAssertEqual(year.count, 366)
            XCTAssertEqual(year.filter { $0.totalFocus > 0 }, [today, tomorrow])
            XCTAssertEqual(year.reduce(0) { $0 + $1.totalFocus }, duration + 120)
        }
    }

    @MainActor
    func testCurrentStreakCountsDailyTotalsAcrossNewYearAndSkipsOnlyUnfinishedToday() throws {
        let model = NFCViewModel()
        let january = try localDate(2025, 1, 1)
        let now = try localDate(2025, 1, 1, hour: 12)
        model.sessionHistory = [
            Session(startDate: try localDate(2024, 12, 28), duration: 600),
            Session(startDate: try localDate(2024, 12, 29), duration: 599),
            Session(startDate: try localDate(2024, 12, 30), duration: 600),
            Session(startDate: try localDate(2024, 12, 31), duration: 600),
            Session(startDate: january, duration: 300),
            Session(startDate: january.addingTimeInterval(3600), duration: 299)
        ]
        XCTAssertEqual(model.timelineStreak(for: january, now: now, calendar: calendar), 2)
        model.sessionHistory.removeLast()
        model.sessionHistory.append(Session(startDate: january.addingTimeInterval(3600), duration: 300))
        XCTAssertEqual(model.timelineStreak(for: january, now: now, calendar: calendar), 3)

        let afterGap = try localDate(2025, 1, 3, hour: 12)
        XCTAssertEqual(model.timelineStreak(for: january, now: afterGap, calendar: calendar), 0)
    }

    @MainActor
    func testPastStreakUsesLongestRunConfinedToSelectedMonth() throws {
        let model = NFCViewModel()
        let february = try localDate(2024, 2, 1)
        let now = try localDate(2024, 3, 3)
        model.sessionHistory = try [
            (1, 30), (1, 31), (2, 1), (2, 2),
            (2, 5), (2, 6), (2, 7),
            (2, 28), (2, 29), (3, 1), (3, 2)
        ].map { month, day in
            Session(startDate: try localDate(2024, month, day), duration: 600)
        }
        XCTAssertEqual(model.timelineStreak(for: february, now: now, calendar: calendar), 3)
        XCTAssertEqual(model.timelineStreak(for: now, now: now, calendar: calendar), 4)
    }

    @MainActor
    func testDailyMinimumSortingAndBrightness() throws {
        let model = NFCViewModel()
        let start = try localDate(2026, 2, 1)
        let first = Session(startDate: start, duration: 60)
        let second = Session(startDate: start.addingTimeInterval(120), duration: 840)
        let short = Session(startDate: start.addingTimeInterval(1200), duration: 30)
        let crossing = Session(startDate: start.addingTimeInterval(-61), duration: 91)
        model.sessionHistory = [second, short, first, crossing]
        let day = try XCTUnwrap(model.generateMonthSummaries(for: start, calendar: calendar).first)
        XCTAssertEqual(day.sessions, [first, second])
        XCTAssertEqual(day.totalFocus, 900)
        XCTAssertEqual(day.dotLevel, .light)
        XCTAssertEqual(model.dotLevel(totalSeconds: 899), .empty)
        XCTAssertEqual(model.dotLevel(totalSeconds: 7200), .medium)
        XCTAssertEqual(model.dotLevel(totalSeconds: 21600), .dense)
        XCTAssertEqual(PortableHistoryRules.summarize(durationsSeconds: model.sessionHistory.map(\.duration)).zapCount, 4)
    }
}
