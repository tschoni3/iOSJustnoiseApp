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

    func testLeadTimeRoundsUpOnlyWhenNeededForFreshStarts() throws {
        let fire = try local(21, 10, 5)
        let schedule = Schedule(name: "Once", modeId: UUID(), date: fire)
        for (secondsUntilStart, adjustment) in [(90.0, 0.0), (89.99, 60), (30, 60), (29.99, 120)] {
            let now = fire.addingTimeInterval(-secondsUntilStart)
            XCTAssertEqual(DeviceActivityBridge.nextFireDate(for: schedule, now: now, calendar: calendar),
                           fire.addingTimeInterval(adjustment))
        }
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
                                                            registeredIn: suite), fire.addingTimeInterval(120))
        }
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
