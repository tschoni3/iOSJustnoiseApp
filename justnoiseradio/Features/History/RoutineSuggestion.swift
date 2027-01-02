import Foundation

/// A proposed local time. The user chooses every repeat day in the schedule editor.
struct RoutineSuggestion: Equatable {
    static let minimumDuration: TimeInterval = 20 * 60
    static let maximumDuration: TimeInterval = 24 * 60 * 60

    let time: Date
    let days: Int

    /// Pass the account's original sessions, before Timeline splits them at midnight.
    static func match(
        current: Session,
        history: [Session],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> RoutineSuggestion? {
        guard let modeID = current.modeID else { return nil }
        func qualifies(_ session: Session) -> Bool {
            session.modeID == modeID && session.eligibleForRoutine == true &&
                session.startDate.timeIntervalSinceReferenceDate.isFinite &&
                session.duration >= minimumDuration && session.duration < maximumDuration
        }
        guard qualifies(current) else { return nil }
        let age = now.timeIntervalSince(current.startDate.addingTimeInterval(current.duration))
        guard age >= 0, age < 24 * 60 * 60 else { return nil }

        func minuteOfDay(_ date: Date) -> Int {
            calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        }

        // Anchor the seven local dates and the tolerance to the unrounded start.
        let anchor = calendar.startOfDay(for: current.startDate)
        let minute = minuteOfDay(current.startDate)
        guard let first = calendar.date(byAdding: .day, value: -6, to: anchor) else { return nil }
        var dates: Set<Date> = [anchor]
        for session in history {
            guard session.id != current.id, qualifies(session),
                  session.startDate >= first, session.startDate < anchor,
                  session.startDate.addingTimeInterval(session.duration) <= current.startDate
            else { continue }
            let gap = abs(minuteOfDay(session.startDate) - minute)
            if min(gap, 1440 - gap) <= 30 {
                dates.insert(calendar.startOfDay(for: session.startDate))
            }
        }
        guard dates.count >= 3 else { return nil }

        // The date only carries the clock time. Skip gaps to preserve the proposed hour.
        let clock = DateComponents(hour: minute / 60, minute: minute % 60 - minute % 5, second: 0)
        guard let tomorrow = calendar.dateInterval(of: .day, for: now)?.end,
              let time = calendar.nextDate(after: tomorrow.addingTimeInterval(-1), matching: clock,
                                           matchingPolicy: .strict, repeatedTimePolicy: .first)
        else { return nil }
        return RoutineSuggestion(time: time, days: dates.count)
    }
}
