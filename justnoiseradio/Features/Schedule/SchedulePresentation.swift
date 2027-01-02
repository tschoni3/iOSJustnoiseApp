import SwiftUI

struct ScheduleListContent: View {
    let schedules: [Schedule]
    let modes: [Mode]
    let authorized: Bool
    let next: (scheduleID: UUID, date: Date)?
    let edit: (Schedule) -> Void
    let setEnabled: (UUID, Bool) -> Void
    let delete: (IndexSet) -> Void
    let add: () -> Void
    var linkedModeID: UUID? = nil

    private var linkedIndex: Int? {
        guard let linkedModeID else { return nil }
        return modes.firstIndex { $0.id == linkedModeID }
    }

    var body: some View {
        VStack(spacing: 16) {
            if let linkedIndex {
                panel
                    .background { ModeLightSurface(index: linkedIndex, compact: false) }
                    .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
            } else {
                panel.mainTabPanel()
            }
            Button(action: add) {
                Label(modes.isEmpty ? "Create a mode" : "New schedule", systemImage: "plus")
            }
            .buttonStyle(JNPrimaryButton())
            .padding(.horizontal, 12)
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, linkedModeID == nil ? 4 : 12)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Color(white: 0.043).ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let linkedIndex {
                    Text(modes[linkedIndex].name).font(.headline)
                } else {
                    Text("Schedule").font(.title.bold())
                }
            }
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 22)
            .padding(.top, 22)
            if schedules.isEmpty {
                ContentUnavailableView {
                    Label("Nothing is planned", systemImage: "calendar.badge.clock")
                } description: {
                    if modes.isEmpty {
                        Text("Create a mode first, then choose when it starts.")
                    } else if linkedModeID != nil {
                        Text("Choose a start time.")
                    } else {
                        Text("Choose a mode and a start time.")
                    }
                    if !authorized { accessNotice }
                }
            } else {
                TimelineView(.everyMinute) { context in
                    scheduleList(at: context.date)
                }
            }
        }
    }

    private var accessNotice: some View {
        Label("Enable Screen Time access to run schedules automatically.", systemImage: "exclamationmark.triangle")
            .font(.subheadline)
            .foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 10)
    }

    private func scheduleList(at now: Date) -> some View {
        List {
            if !authorized {
                accessNotice
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else if let next, next.date > now,
                      let schedule = schedules.first(where: { $0.id == next.scheduleID && $0.isEnabled }),
                      let index = modes.firstIndex(where: { $0.id == schedule.modeId }) {
                Button { edit(schedule) } label: {
                    NextScheduleCard(date: next.date, name: schedule.name, light: HomeLight.color(index))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Edit schedule")
                .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 14, trailing: 12))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            ForEach(schedules) { schedule in
                let index = modes.firstIndex { $0.id == schedule.modeId }
                ScheduleRow(schedule: schedule, modeName: index.map { modes[$0].name },
                            modeIndex: index, edit: { edit(schedule) },
                            enabled: Binding(get: { schedule.isUpcoming(at: now) },
                                             set: { setEnabled(schedule.id, $0) }),
                            linked: linkedModeID != nil)
                    .listRowInsets(EdgeInsets(top: linkedModeID == nil ? 13 : 6, leading: 16,
                                             bottom: linkedModeID == nil ? 13 : 6, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(.white.opacity(0.10))
                    .listRowSeparator(schedule.id == schedules.last?.id ? .hidden : .visible, edges: .bottom)
                    .listRowSeparator(.hidden, edges: .top)
            }
            .onDelete(perform: delete)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }
}

private struct NextScheduleCard: View {
    let date: Date
    let name: String
    let light: Color
    @ScaledMetric(relativeTo: .largeTitle) private var timeSize: CGFloat = 70

    private var day: String {
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInTomorrow(date) { return "Tomorrow" }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("Up next · \(day)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.84))
                Spacer(minLength: 0)
                Image(systemName: "pencil")
                    .font(.system(size: 16, weight: .medium))
                    .frame(width: 32, height: 32)
                    .background(.white.opacity(0.10), in: Circle())
                    .accessibilityHidden(true)
            }
            Text(date, style: .time)
                .font(ZapTimerFont.font(size: timeSize))
                .lineLimit(1)
                .minimumScaleFactor(0.3)
                .monospacedDigit()
            Text(name)
                .font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white)
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
            shape.fill(Color(white: 0.05).mix(with: light, by: 0.06)
                .shadow(.inner(color: light.opacity(0.22), radius: 16)))
                .overlay {
                    shape.fill(EllipticalGradient(colors: [light, light.opacity(0.32), .clear],
                                                  center: UnitPoint(x: 0.80, y: 1.24), endRadiusFraction: 0.95))
                }
                .overlay { shape.strokeBorder(light.opacity(0.32)) }
        }
        .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct ScheduleRow: View {
    let schedule: Schedule
    let modeName: String?
    let modeIndex: Int?
    let edit: () -> Void
    @Binding var enabled: Bool
    var linked = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var details: String {
        let days = Set(schedule.repeatWeekdays)
        let timing = days.isEmpty
            ? "Once · " + schedule.date.formatted(date: .abbreviated, time: .omitted)
            : ScheduleDays.label(days)
        guard !linked, let modeName, modeName != schedule.name else { return timing }
        return modeName + " · " + timing
    }

    private var time: some View {
        Text(schedule.date, style: .time)
            .font(.headline.monospacedDigit())
            .foregroundStyle(enabled ? .white : Color(white: 0.65))
            .fixedSize()
    }

    var body: some View {
        let stacked = typeSize >= .xxLarge
        HStack(spacing: linked ? 9 : 14) {
            Button(action: edit) {
                HStack(spacing: linked ? 10 : 12) {
                    if !typeSize.isAccessibilitySize {
                        if let modeIndex {
                            ModeLightSurface(index: modeIndex, compact: true)
                                .frame(width: linked ? 37 : 48, height: linked ? 37 : 48)
                                .opacity(enabled ? 1 : 0.45)
                        } else {
                            Image(systemName: "questionmark")
                                .frame(width: 48, height: 48)
                                .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
                                .accessibilityHidden(true)
                        }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(schedule.name).font(.headline)
                            .foregroundStyle(enabled ? .white : Color(white: 0.76))
                        if stacked { time }
                        if modeName == nil {
                            Text("Unknown mode").font(.subheadline).foregroundStyle(.orange)
                        }
                        Text(details).font(.subheadline).foregroundStyle(Color(white: 0.68))
                        if let fired = schedule.lastFireDate {
                            Text("Last used: \(fired.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
                    if !stacked { time }
                }
                .frame(minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edit schedule")
            Toggle("Enable \(schedule.name)", isOn: $enabled)
                .labelsHidden()
                .tint(.green)
        }
        .padding(.horizontal, linked ? 12 : 0)
        .padding(.vertical, linked ? 12 : 0)
        .background {
            if linked { RoundedRectangle(cornerRadius: 22).fill(Color(white: 0.16)) }
        }
    }
}

enum ScheduleDays {
    static let order = [2, 3, 4, 5, 6, 7, 1]
    static let names = ["", "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    static func label(_ days: Set<Weekday>) -> String {
        if days.isEmpty { return "Once" }
        if days == Set(order) { return "Every day" }
        if days == [2, 3, 4, 5, 6] { return "Weekdays" }
        if days == [7, 1] { return "Weekends" }
        return order.filter(days.contains).map { String(names[$0].prefix(3)) }.joined(separator: ", ")
    }
}

#Preview("Schedules") {
    let modes = [Mode(name: "Work"), Mode(name: "Study")]
    let date = Date().addingTimeInterval(3600)
    let work = Schedule(name: "Morning focus", modeId: modes[0].id, date: date, repeatWeekdays: [2, 3, 4, 5, 6])
    let study = Schedule(name: "Study", modeId: modes[1].id, date: date, isEnabled: false)
    MainTabs(selection: .constant(.schedule), settings: {}) { Color.clear } schedule: {
        ScheduleListContent(schedules: [work, study], modes: modes, authorized: true, next: (work.id, date),
                            edit: { _ in }, setEnabled: { _, _ in }, delete: { _ in }, add: {})
    } timeline: { Color.clear }
}
