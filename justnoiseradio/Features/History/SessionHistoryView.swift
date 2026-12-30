import SwiftUI

enum HistoryViewMode {
    case month, year
}

struct SessionHistoryView: View {
    @EnvironmentObject private var model: NFCViewModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var month = Date()

    var body: some View {
        let days = model.generateMonthSummaries(for: month)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                monthHeader(days)
                DayDotGridView(viewMode: .month, days: days, modeNames: model.modes.map(\.name))
                    .id(days.first?.date)
            }
            .padding(.horizontal, 14)
            .padding(.top, 18)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity)
        }
        .mainTabPanel()
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Color(white: 0.043).ignoresSafeArea())
        .tint(.white)
        .preferredColorScheme(.dark)
    }

    private func monthHeader(_ days: [DaySummary]) -> some View {
        let calendar = Calendar.current
        let now = Date()
        let current = calendar.isDate(month, equalTo: now, toGranularity: .month)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 5) {
            layout {
                NavigationLink {
                    TimelineYearView(month: month)
                } label: {
                    HStack(spacing: 7) {
                        if calendar.isDate(month, equalTo: now, toGranularity: .year) {
                            Text(month, format: .dateTime.month(.wide))
                        } else {
                            Text(month, format: .dateTime.month(.wide).year())
                        }
                        Image(systemName: "chevron.down")
                            .font(.subheadline.bold())
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .font(.title.bold())
                    .multilineTextAlignment(.leading)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHint("Show the year containing this month")
                .accessibilityIdentifier("timeline.showYear")
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                if let first = days.first?.date {
                    HStack(spacing: 8) {
                        monthButton(-1, relativeTo: first, enabled: model.sessionHistory.contains { $0.startDate < first })
                        monthButton(1, relativeTo: first, enabled: !current && first < now)
                    }
                }
            }
            if model.sessionHistory.isEmpty {
                Text("Your first session shows up here. The longer you protect a day, the brighter it gets.")
                    .foregroundStyle(Color(white: 0.73))
            } else {
                ProtectedDuration(days: days)
                let streak = model.timelineStreak(for: month, now: now)
                let count = streak == 1 ? "1 day" : "\(streak) days"
                Text(streak == 0 ? "No streak yet" : current ? "\(count) in a row" : "Longest streak · \(count)")
                    .foregroundStyle(Color(white: 0.73))
                    .accessibilityHint("Ten minutes of protected time counts as a day.")
            }
        }
        .padding(.horizontal, 6)
    }

    private func monthButton(_ step: Int, relativeTo first: Date, enabled: Bool) -> some View {
        Button {
            if let date = Calendar.current.date(byAdding: .month, value: step, to: first) {
                month = date
            }
        } label: {
            Image(systemName: step < 0 ? "chevron.backward" : "chevron.forward")
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(Color(white: 0.16), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.38)
        .accessibilityLabel(step < 0 ? "Previous month" : "Next month")
    }
}

struct TimelineYearView: View {
    @EnvironmentObject private var model: NFCViewModel
    let month: Date

    var body: some View {
        let days = model.generateYearSummaries(now: month)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(month, format: .dateTime.year())
                        .font(.title.bold())
                        .accessibilityAddTraits(.isHeader)
                    ProtectedDuration(days: days)
                    if let today = days.firstIndex(where: { Calendar.current.isDateInToday($0.date) }) {
                        let remaining = days.count - today - 1
                        let percent = (today + 1) * 100 / days.count
                        Text("\(remaining)d left · \(percent)%")
                            .foregroundStyle(.secondary)
                            .font(.subheadline)
                    }
                }
                .padding(.horizontal, 6)
                DayDotGridView(viewMode: .year, days: days, modeNames: model.modes.map(\.name))
                TimelineTotals(sessions: model.sessionHistory)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 28)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(Color(white: 0.085).ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("timeline.year")
    }
}

private struct ProtectedDuration: View {
    let days: [DaySummary]

    var body: some View {
        let total = days.reduce(0) { $0 + $1.totalFocus }
        let duration = PortableHistoryRules.formatDuration(totalSeconds: total, style: .summary)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(duration).font(.title2.weight(.semibold))
            Text("protected").foregroundStyle(Color(white: 0.73))
        }
        .accessibilityElement(children: .combine)
    }
}

private struct TimelineTotals: View {
    let sessions: [Session]

    var body: some View {
        // All-time includes subminute sessions. Merging their time must not reduce the Zap count.
        let totals = PortableHistoryRules.summarize(durationsSeconds: ProtectedTime.durations(sessions))
        VStack(alignment: .leading, spacing: 10) {
            Text("All time").font(.headline)
            HStack(alignment: .top, spacing: 16) {
                statistic("Zaps", value: String(sessions.count))
                statistic("Protected attention", value: totals.protectedAttentionLabel)
            }
        }
        .padding(.horizontal, 6)
    }

    private func statistic(_ label: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(ZapTimerFont.font(size: 32)).lineLimit(1).minimumScaleFactor(0.55)
            Text(label).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Timeline") {
    let model = NFCViewModel()
    let today = Calendar.current.startOfDay(for: Date())
    let preview = (0..<45).compactMap { offset -> Session? in
        guard offset % 5 != 2, let date = Calendar.current.date(byAdding: .day, value: -offset, to: today) else { return nil }
        return Session(startDate: date, duration: [2700, 8700, 0, 23400, 5400][offset % 5], modeName: "Work")
    }
    return MainTabs(selection: .constant(.timeline), settings: {}) {
        Color.clear
    } schedule: { Color.clear } timeline: {
        SessionHistoryView().environmentObject(model).onAppear { model.sessionHistory = preview }
    }
}
