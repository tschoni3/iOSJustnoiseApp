import SwiftUI

struct ActiveSessionToday: View {
    let history: [Session]
    let elapsed: TimeInterval
    let accent: Color

    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var completed: [Range<Date>] = []

    private struct HistoryDay: Equatable {
        let history: [Session]
        let midnight: Date
    }

    var body: some View {
        let now = Date()
        let day = HistoryDay(history: history, midnight: calendar.startOfDay(for: now))
        let summary = TodayProtection(completed: completed, elapsed: elapsed, now: now, calendar: calendar)
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Protected today")
                Spacer(minLength: 8)
                Text(verbatim: summary.durationLabel).fontWeight(.semibold).monospacedDigit()
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)

            VStack(spacing: 8) {
                HStack(spacing: 0) {
                    ForEach(summary.ticks.indices, id: \.self) { i in
                        tick(summary.ticks[i], at: i)
                    }
                }
                HStack(spacing: 0) {
                    ForEach(typeSize.isAccessibilitySize ? [0, 12, 24] : [0, 6, 12, 18, 24], id: \.self) { hour in
                        if hour > 0 { Spacer(minLength: 8) }
                        Text(verbatim: "\(hour):00")
                    }
                }
                .font(.caption.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(.white.opacity(0.75))
            }
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityHidden(true)
        }
        .foregroundStyle(.white)
        .padding(12)
        .background(.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        // The timer changes every second. Only filter the history when it or the day changes.
        .onChange(of: day, initial: true) { _, input in
            completed = TodayProtection.intervals(input.history, since: input.midnight, through: now)
        }
    }

    private func tick(_ state: TodayProtection.Tick, at index: Int) -> some View {
        let height: CGFloat
        let color: Color
        switch state {
        case .empty:
            height = index % 12 == 0 ? 18 : 10
            color = .white.opacity(0.35)
        case .completed:
            height = 22
            color = .white.opacity(0.76)
        case .live, .current:
            height = state == .current ? 28 : 22
            color = accent
        }
        return Capsule().fill(color)
            .frame(width: state == .empty ? 2 : 3, height: height)
            .frame(maxWidth: .infinity)
    }
}

/// Count covered time once, leaving the original sessions available for counts and details.
enum ProtectedTime {
    static func intervals(_ sessions: [Session], within day: Range<Date>? = nil) -> [Range<Date>] {
        let slices = sessions.compactMap { session -> Range<Date>? in
            guard session.duration.isFinite, session.duration > 0 else { return nil }
            let end = session.startDate.addingTimeInterval(session.duration)
            guard end > session.startDate else { return nil }
            let interval = session.startDate..<end
            guard let day else { return interval }
            // Apply the Timeline's daily minimum before combining adjacent or overlapping slices.
            let slice = interval.clamped(to: day)
            return slice.upperBound.timeIntervalSince(slice.lowerBound) >= 60 ? slice : nil
        }
        return Array(RangeSet<Date>(slices).ranges)
    }

    static func durations(_ sessions: [Session]) -> [TimeInterval] {
        intervals(sessions).map { $0.upperBound.timeIntervalSince($0.lowerBound) }
    }
}

struct TodayProtection {
    enum Tick { case empty, completed, live, current }
    let seconds: TimeInterval
    let ticks: [Tick]
    var durationLabel: String {
        PortableHistoryRules.formatDuration(totalSeconds: seconds, style: .dayDetail)
    }

    static func intervals(_ history: [Session], since midnight: Date, through now: Date) -> [Range<Date>] {
        guard midnight < now else { return [] }
        return ProtectedTime.intervals(history, within: midnight..<now)
    }

    init(completed: [Range<Date>], elapsed: TimeInterval, now: Date, calendar: Calendar) {
        let midnight = calendar.startOfDay(for: now)
        let live = elapsed.isFinite ? min(max(0, elapsed), now.timeIntervalSince(midnight)) : 0
        let liveStart = now.addingTimeInterval(-live)
        var total = live
        var marks = Array(repeating: Tick.empty, count: 49)

        // Count real seconds, but place each tick at its local clock time, even on DST days.
        func mark(_ start: Date, _ end: Date, _ tick: Tick) {
            var slot = midnight.addingTimeInterval(floor(start.timeIntervalSince(midnight) / 1800) * 1800)
            while slot < end {
                let time = calendar.dateComponents([.hour, .minute], from: slot)
                let index = (time.hour ?? 0) * 2 + (time.minute ?? 0) / 30
                marks[index] = tick
                slot = slot.addingTimeInterval(1800)
            }
        }
        for range in completed {
            let start = max(midnight, range.lowerBound)
            let end = min(liveStart, range.upperBound)
            guard start < end else { continue }
            total += end.timeIntervalSince(start)
            mark(start, end, .completed)
        }
        if live > 0 { mark(liveStart, now, .live) }
        let time = calendar.dateComponents([.hour, .minute], from: now)
        marks[(time.hour ?? 0) * 2 + ((time.minute ?? 0) + 15) / 30] = .current
        seconds = total
        ticks = marks
    }
}
