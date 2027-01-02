import Foundation
import XCTest
@testable import justnoiseradio

final class ScheduleEditorTests: XCTestCase {
    func testCloseRepeatReviewsTheFirstDateAndKeepsTheChosenTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
        let monday = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-01-04T11:05:00Z"))
        let wednesday = try XCTUnwrap(calendar.date(byAdding: .day, value: 2, to: monday))
        let plan = Schedule(name: "Focus", modeId: UUID(), date: monday, repeatWeekdays: [2, 4])
        for seconds in [90.5, 89, 60, 30, 29, 5] {
            let now = monday.addingTimeInterval(-seconds)
            let review = ScheduleEditorTime.repeatStartToReview(for: plan, now: now,
                                                                calendar: calendar, registeredIn: nil)
            XCTAssertEqual(review, wednesday)
            let confirmedAt = now.addingTimeInterval(1)
            XCTAssertNil(ScheduleEditorTime.repeatStartToReview(for: plan, confirmed: review, now: confirmedAt,
                                                               calendar: calendar, registeredIn: nil))
            XCTAssertEqual(DeviceActivityBridge.nextFireDate(for: plan, now: confirmedAt.addingTimeInterval(0.3),
                                                            calendar: calendar), review)
        }
        XCTAssertNil(ScheduleEditorTime.repeatStartToReview(for: plan, now: monday.addingTimeInterval(-91),
                                                           calendar: calendar, registeredIn: nil))
        // A fast tap during the handoff second cannot authorize an earlier registration.
        XCTAssertEqual(ScheduleEditorTime.repeatStartToReview(for: plan, confirmed: wednesday,
                                                             now: monday.addingTimeInterval(-90.5),
                                                             calendar: calendar, registeredIn: nil), wednesday)
        XCTAssertNil(ScheduleEditorTime.repeatStartToReview(for: plan, now: monday,
                                                           calendar: calendar, registeredIn: nil))
        // A confirmation left open past its first date must not authorize a different start.
        XCTAssertEqual(ScheduleEditorTime.repeatStartToReview(for: plan, confirmed: wednesday, now: wednesday,
                                                             calendar: calendar, registeredIn: nil),
                       calendar.date(byAdding: .day, value: 7, to: monday))
    }

    func testReenablingACloseRepeatRequiresReviewAndCancelLeavesItDisabled() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let fire = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-01-04T12:05:00Z"))
        let now = fire.addingTimeInterval(-5)
        let off = Schedule(name: "Focus", modeId: UUID(), date: fire, repeatWeekdays: [2],
                           isEnabled: false, lastFireDate: fire.addingTimeInterval(-604800))
        XCTAssertNil(ScheduleEditorTime.repeatStartToReview(for: off, now: now, calendar: calendar, registeredIn: nil))
        let draft = try XCTUnwrap(ScheduleEditorTime.reviewWhenEnabling(off, now: now, calendar: calendar))
        XCTAssertEqual(draft.id, off.id)
        XCTAssertTrue(draft.isEnabled)
        XCTAssertNil(draft.lastFireDate)
        XCTAssertEqual(draft.date, fire)
        XCTAssertFalse(off.isEnabled)
        XCTAssertNotNil(off.lastFireDate)
        XCTAssertEqual(ScheduleEditorTime.repeatStartToReview(for: draft, now: now, calendar: calendar,
                                                             registeredIn: nil),
                       calendar.date(byAdding: .day, value: 7, to: fire))
        XCTAssertNil(ScheduleEditorTime.reviewWhenEnabling(off, now: fire.addingTimeInterval(-180),
                                                          calendar: calendar))
    }

    func testOneTimeWheelPreviewAndSystemStartAgree() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let day = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-30T00:00:00Z"))
        let now = day.addingTimeInterval(10 * 3600 + 5 * 60 + 30)
        let window = ScheduleEditorTime(now: now, calendar: calendar)
        let start = window.validStart(now.addingTimeInterval(-30))
        XCTAssertEqual(start, day.addingTimeInterval(10 * 3600 + 10 * 60))
        let summary = ScheduleEditorSummary.text(mode: "Work", date: start, weekdays: [], enabled: true,
                                                 locale: Locale(identifier: "en_GB"), calendar: calendar)
        XCTAssertTrue(summary.contains("30 Dec 2026 at 10:10"), summary)
        let plan = Schedule(name: "Morning", modeId: UUID(), date: start)
        XCTAssertEqual(DeviceActivityBridge.nextFireDate(for: plan, now: now.addingTimeInterval(0.3),
                                                        calendar: calendar), start)
        XCTAssertEqual(window.validStart(start.addingTimeInterval(15.7)), start)
    }

    func testSavedDraftMustBeReviewedAgainWhenItsLeadTimeElapses() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let planned = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-30T10:10:00Z"))
        let first = ScheduleEditorTime(now: planned.addingTimeInterval(-91), calendar: calendar)
        XCTAssertEqual(first.validStart(planned), planned)
        let stale = ScheduleEditorTime(now: planned.addingTimeInterval(-90.5), calendar: calendar)
        XCTAssertEqual(stale.validStart(planned), planned.addingTimeInterval(300))
        XCTAssertEqual(stale.validStart(planned.addingTimeInterval(86400)), planned.addingTimeInterval(86400))
    }

    func testLastSlotBeforeMidnightShowsTheActualNewDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-31T22:59:30Z"))
        let window = ScheduleEditorTime(now: now, calendar: calendar)
        let start = window.validStart(now)
        XCTAssertEqual(calendar.component(.year, from: start), 2027)
        XCTAssertEqual(calendar.component(.hour, from: start), 0)
        XCTAssertEqual(calendar.component(.minute, from: start), 5)
        var plan = Schedule(name: "Late", modeId: UUID(), date: start)
        XCTAssertEqual(DeviceActivityBridge.nextFireDate(for: plan, now: now, calendar: calendar), start)
        XCTAssertTrue(plan.isUpcoming(at: now))
        XCTAssertFalse(plan.isUpcoming(at: start))
        XCTAssertNil(DeviceActivityBridge.nextFireDate(for: plan, now: start, calendar: calendar))
        plan.repeatWeekdays = [6]
        XCTAssertTrue(plan.isUpcoming(at: start))
        plan.isEnabled = false
        XCTAssertFalse(plan.isUpcoming(at: start))
    }

    private func summary(_ weekdays: Set<Weekday>, mode: String = "Work",
                         enabled: Bool = true, offset: Int = 0) throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: offset * 3600))
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-01-03T22:05:00Z"))
        return ScheduleEditorSummary.text(mode: mode, date: date, weekdays: weekdays,
                                          enabled: enabled, locale: Locale(identifier: "en_GB"),
                                          calendar: calendar)
    }

    func testOneTimeDateAndTimeUseTheSameLocalDayAcrossMidnight() throws {
        let local = try summary([], mode: "Night shift", offset: 3)
        XCTAssertTrue(local.contains("Night shift"))
        XCTAssertTrue(local.contains("4 Jan 2027"))
        // Foundation can localize the hour with or without a leading zero.
        XCTAssertTrue(local.hasSuffix(" at 1:05.") || local.hasSuffix(" at 01:05."), local)
        XCTAssertTrue(try summary([]).contains("3 Jan 2027"))
    }

    func testRepeatingPresetsAndCustomDaysUsePickerOrder() throws {
        XCTAssertEqual(try summary([2, 3, 4, 5, 6]), "Work is set for weekdays at 22:05.")
        XCTAssertEqual(try summary([1, 7]), "Work is set for weekends at 22:05.")
        XCTAssertEqual(try summary(Set(1...7)), "Work is set for every day at 22:05.")
        XCTAssertEqual(try summary([1]), "Work is set for every Sunday at 22:05.")
        XCTAssertEqual(try summary([1, 4, 2]), "Work is set for Mon, Wed, Sun at 22:05.")
    }

    func testEditingDisabledPlanDescribesTheDraftWithoutPromisingAStart() throws {
        let disabled = try summary([6], mode: "Focus", enabled: false)
        XCTAssertEqual(disabled, "Focus is set for every Friday at 22:05. This schedule is off.")
        XCTAssertFalse(try summary([6], mode: "Focus").contains("off"))
    }
}
