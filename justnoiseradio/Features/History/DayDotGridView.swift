import SwiftUI

struct DayDotGridView: View {
    let viewMode: HistoryViewMode
    let days: [DaySummary]
    let modeNames: [String]
    @State private var selectedDate: Date?
    @State private var presentedDay: DaySummary?

    private var selection: DaySummary? {
        guard viewMode == .month else { return nil }
        return days.first { $0.date == selectedDate }
            ?? days.first { Calendar.current.isDateInToday($0.date) }
            ?? days.last { $0.totalFocus > 0 }
            ?? days.last
    }

    var body: some View {
        let selected = selection
        let calendar = Calendar.current
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: viewMode == .year ? 19 : 7)
        VStack(spacing: 16) {
            LazyVGrid(columns: columns, spacing: 0) {
                if viewMode != .year, let first = days.first {
                    // Monday first, as in the schedule picker.
                    ForEach(0..<7, id: \.self) { i in
                        Text(calendar.veryShortStandaloneWeekdaySymbols[(i + 1) % 7])
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 6)
                            .accessibilityHidden(true)
                    }
                    let offset = (calendar.component(.weekday, from: first.date) + 5) % 7
                    ForEach(-offset..<0, id: \.self) { _ in
                        Color.clear.frame(height: 1).accessibilityHidden(true)
                    }
                }
                ForEach(days) { day in
                    let chosen = day.date == selected?.date
                    Button {
                        if viewMode == .month {
                            selectedDate = day.date
                        } else {
                            presentedDay = day
                        }
                    } label: {
                        DayDotView(day: day, viewMode: viewMode, selected: chosen)
                    }
                    .buttonStyle(.plain)
                    .disabled(day.date > Date())
                    .accessibilityLabel(day.date.formatted(date: .complete, time: .omitted))
                    .accessibilityValue("\(protectedTime(day.totalFocus)) protected")
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            if let selected {
                DayDetail(day: selected, modeNames: modeNames)
            }
        }
        .sheet(item: $presentedDay) { day in
            NavigationStack {
                ScrollView {
                    DayDetail(day: day, modeNames: modeNames)
                        .padding(.horizontal)
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Close", systemImage: "xmark") { presentedDay = nil }
                            .labelStyle(.iconOnly)
                            .tint(.white)
                    }
                }
            }
            .preferredColorScheme(.dark)
            .presentationDetents([.medium, .large])
        }
    }
}

private func protectedTime(_ duration: TimeInterval) -> String {
    PortableHistoryRules.formatDuration(totalSeconds: duration, style: .dayDetail)
}

private struct DayDetail: View {
    let day: DaySummary
    let modeNames: [String]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            rowLayout {
                if Calendar.current.isDate(day.date, equalTo: Date(), toGranularity: .year) {
                    Text(day.date, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                } else {
                    Text(day.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
                }
                Spacer(minLength: 0)
                Text(protectedTime(day.totalFocus)).monospacedDigit()
            }
            .font(.subheadline.weight(.semibold))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if day.sessions.isEmpty {
                Text("No sessions this day.").foregroundStyle(.secondary)
            }
            ForEach(day.sessions) { session in
                Divider()
                HStack(spacing: 12) {
                    let name = session.modeName ?? ""
                    // Older history only includes a name. Leave ambiguous matches neutral.
                    if let index = modeNames.firstIndex(of: name), modeNames.lastIndex(of: name) == index {
                        ModeLightSurface(index: index, compact: true).frame(width: 40, height: 40)
                    } else {
                        RoundedRectangle(cornerRadius: 13).fill(Color(white: 0.23))
                            .frame(width: 40, height: 40)
                    }
                    rowLayout {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(name.isEmpty ? "Focus" : name).font(.body.weight(.medium))
                            let end = session.startDate.addingTimeInterval(session.duration)
                            Text("\(session.startDate, style: .time) – \(end, style: .time)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Text(protectedTime(session.duration))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .layoutPriority(1)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private var rowLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 4))
    }
}
