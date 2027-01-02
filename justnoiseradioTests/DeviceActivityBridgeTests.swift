import DeviceActivity
import XCTest
@testable import justnoiseradio

final class DeviceActivityBridgeTests: XCTestCase {
    private var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return result
    }

    private func local(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 12) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day,
                                                        hour: hour, minute: minute)))
    }

    private func registered(_ schedule: Schedule) throws -> UserDefaults {
        let name = "DeviceActivityBridgeTests.\(UUID().uuidString)"
        let suite = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { suite.removePersistentDomain(forName: name) }
        suite.set(schedule.id.uuidString, forKey: SharedKeys.activeScheduleIdKey)
        suite.set(Int(schedule.date.timeIntervalSince1970), forKey: SharedKeys.plannedStartKey)
        suite.set(schedule.repeatWeekdays, forKey: SharedKeys.allowedWeekdaysKey)
        return suite
    }

    func testPastMondayOnlyStartUsesNextMondayAndStillPrefersEarlierSelectedDays() throws {
        let monday = try local(21, 9)
        var schedule = Schedule(name: "Work", modeId: UUID(), date: monday, repeatWeekdays: [2])
        let now = try local(21, 10)
        XCTAssertEqual(DeviceActivityBridge.nextFireDate(for: schedule, now: now, calendar: calendar),
                       try local(28, 9))
        XCTAssertEqual(DeviceActivityBridge.nextFireDate(for: schedule, now: monday, calendar: calendar),
                       try local(28, 9))
        schedule.repeatWeekdays = [2, 4]
        XCTAssertEqual(DeviceActivityBridge.nextFireDate(for: schedule, now: now, calendar: calendar),
                       try local(23, 9))
    }

    func testWeeklyStartKeepsLocalHourWhenClocksChange() throws {
        let monday = try local(23, 9, month: 3)
        let schedule = Schedule(name: "Work", modeId: UUID(), date: monday, repeatWeekdays: [2])
        let next = DeviceActivityBridge.nextFireDate(for: schedule, now: monday, calendar: calendar)
        XCTAssertEqual(next, try local(30, 9, month: 3))
    }

    func testChangingRepeatSettingsRequiresNewRegistrationEvenWithSameNextStart() throws {
        let fire = try local(21, 9)
        var schedule = Schedule(name: "Work", modeId: UUID(), date: fire)
        let suite = try registered(schedule)
        XCTAssertTrue(DeviceActivityBridge.registrationMatches(schedule, fire: fire, in: suite))
        schedule.repeatWeekdays = [2]
        XCTAssertFalse(DeviceActivityBridge.registrationMatches(schedule, fire: fire, in: suite))
        suite.set([2, 4], forKey: SharedKeys.allowedWeekdaysKey)
        XCTAssertFalse(DeviceActivityBridge.registrationMatches(schedule, fire: fire, in: suite))
        schedule.repeatWeekdays = [4, 2]
        XCTAssertTrue(DeviceActivityBridge.registrationMatches(schedule, fire: fire, in: suite))
        XCTAssertFalse(DeviceActivityBridge.registrationMatches(schedule, fire: fire.addingTimeInterval(60), in: suite))
        schedule.repeatWeekdays = []
        XCTAssertFalse(DeviceActivityBridge.registrationMatches(schedule, fire: fire, in: suite))
    }

    func testExpiredOneOffNeverRollsToAnotherDate() throws {
        let fire = try local(21, 10, 5)
        let schedule = Schedule(name: "Once", modeId: UUID(), date: fire)
        for offset in [0.0, 30, 86_400] {
            XCTAssertNil(DeviceActivityBridge.nextFireDate(for: schedule, now: fire.addingTimeInterval(offset),
                                                          calendar: calendar))
        }
    }

    func testLeadTimeRoundsUpOnlyWhenNeededForFreshOneOffs() throws {
        let fire = try local(21, 10, 5)
        let schedule = Schedule(name: "Once", modeId: UUID(), date: fire)
        for (secondsUntilStart, adjustment) in [(90.0, 0.0), (89.99, 60), (30, 60), (29.99, 120)] {
            let now = fire.addingTimeInterval(-secondsUntilStart)
            XCTAssertEqual(DeviceActivityBridge.nextFireDate(for: schedule, now: now, calendar: calendar),
                           fire.addingTimeInterval(adjustment))
        }
    }

    func testFreshRepeatNeverRegistersALaterClockTime() throws {
        let monday = try local(21, 12, 5)
        let nextMonday = try local(28, 12, 5)
        let plan = Schedule(name: "Focus", modeId: UUID(), date: monday, repeatWeekdays: [2])
        for seconds in [180.0, 90, 89.99, 60, 30, 29, 5] {
            let fire = try XCTUnwrap(DeviceActivityBridge.nextFireDate(
                for: plan, now: monday.addingTimeInterval(-seconds), calendar: calendar
            ))
            XCTAssertEqual(fire, seconds >= 90 ? monday : nextMonday)
            let monitor = DeviceActivityBridge.monitoringSchedule(fire: fire, repeating: true, calendar: calendar)
            XCTAssertEqual(monitor.intervalStart.hour, 12)
            XCTAssertEqual(monitor.intervalStart.minute, 5)
        }
    }

    func testTooCloseAtMidnightFindsTheNextSelectedDayEvenEightDatesAway() throws {
        let monday = try local(21, 0)
        var plan = Schedule(name: "Sleep", modeId: UUID(), date: monday, repeatWeekdays: [2])
        let now = monday.addingTimeInterval(-60)
        XCTAssertEqual(DeviceActivityBridge.nextFireDate(for: plan, now: now, calendar: calendar),
                       try local(28, 0))
        plan.repeatWeekdays = [2, 4]
        XCTAssertEqual(DeviceActivityBridge.nextFireDate(for: plan, now: now, calendar: calendar),
                       try local(23, 0))
    }

    func testCloseRepeatSkipsMissingLocalMinuteInsteadOfChangingTheMonitorClock() throws {
        let sunday = try local(22, 2, 30, month: 3)
        let plan = Schedule(name: "Rest", modeId: UUID(), date: sunday, repeatWeekdays: [1])
        // Berlin skips 02:30 on March 29, 2026.
        let now = sunday.addingTimeInterval(-15)
        let first = try local(5, 2, 30, month: 4)
        XCTAssertEqual(DeviceActivityBridge.nextFireDate(for: plan, now: now, calendar: calendar), first)
        XCTAssertEqual(ScheduleEditorTime.repeatStartToReview(for: plan, now: now, calendar: calendar,
                                                             registeredIn: nil), first)
    }

    func testRebalancingWithinLeadTimePreservesAlreadyRegisteredStarts() throws {
        let fire = try local(21, 10, 5)
        let now = fire.addingTimeInterval(-22)
        for days in [[], [2]] {
            let schedule = Schedule(name: "Work", modeId: UUID(), date: fire, repeatWeekdays: days)
            let suite = try registered(schedule)
            XCTAssertEqual(DeviceActivityBridge.nextFireDate(for: schedule, now: now, calendar: calendar,
                                                            registeredIn: suite), fire)
            suite.removeObject(forKey: SharedKeys.activeScheduleIdKey)
            XCTAssertEqual(DeviceActivityBridge.nextFireDate(for: schedule, now: now, calendar: calendar,
                                                            registeredIn: suite),
                           days.isEmpty ? fire.addingTimeInterval(120) : try local(28, 10, 5))
        }
    }

    func testReviewPreservesArmedRepeatUntilWeekdaysChange() throws {
        let fire = try local(21, 12, 5)
        let now = fire.addingTimeInterval(-5)
        var plan = Schedule(name: "Focus", modeId: UUID(), date: fire, repeatWeekdays: [2])
        let suite = try registered(plan)
        XCTAssertNil(ScheduleEditorTime.repeatStartToReview(for: plan, now: now, calendar: calendar,
                                                           registeredIn: suite))
        plan.repeatWeekdays = [2, 4]
        XCTAssertEqual(ScheduleEditorTime.repeatStartToReview(for: plan, now: now, calendar: calendar,
                                                             registeredIn: suite), try local(23, 12, 5))
    }

    func testOneOffMonitorContainsBothDatesAcrossNewYearAndRecurringMonitorUsesClockOnly() throws {
        let fire = try local(31, 23, 55)
        let once = DeviceActivityBridge.monitoringSchedule(fire: fire, repeating: false, calendar: calendar)
        XCTAssertFalse(once.repeats)
        XCTAssertEqual(calendar.date(from: once.intervalStart), fire)
        XCTAssertEqual(calendar.date(from: once.intervalEnd), fire.addingTimeInterval(20 * 60))

        let recurring = DeviceActivityBridge.monitoringSchedule(fire: fire, repeating: true, calendar: calendar)
        XCTAssertTrue(recurring.repeats)
        XCTAssertNil(recurring.intervalStart.day)
        XCTAssertNil(recurring.intervalEnd.day)
        XCTAssertEqual(recurring.intervalStart.hour, 23)
        XCTAssertEqual(recurring.intervalEnd.hour, 0)
        XCTAssertEqual(recurring.intervalEnd.minute, 15)
    }
}
