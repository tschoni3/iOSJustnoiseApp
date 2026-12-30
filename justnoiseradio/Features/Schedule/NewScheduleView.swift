//
//  NewScheduleView.swift
//
import SwiftUI

struct NewScheduleView: View {
    @EnvironmentObject var nfcViewModel: NFCViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSize
    @FocusState private var editingName: Bool

    @State private var name: String = ""
    @State private var date = ScheduleEditorTime().earliest
    @State private var timeWindow = ScheduleEditorTime()
    @State private var needsTimeReview = false
    @State private var selectedModeId: UUID?               // primitive selection
    @State private var selectedWeekdays: Set<Weekday> = [] // 1=Sun .. 7=Sat
    @State private var didHydrate = false
    @State private var modeToEdit: Mode?
    @State private var creatingMode = false

    var editingSchedule: Schedule?
    var initialDraft: Schedule?

    // Resolve the selected Mode from the id (or fall back to the VM’s default)
    private var selectedModeResolved: Mode? {
        if let id = selectedModeId { return nfcViewModel.modes.first { $0.id == id } }
        return nfcViewModel.selectedMode
    }

    private var hasTargets: Bool { selectedModeResolved?.selectedApps.hasBlockingTargets == true }
    private var canSave: Bool { hasTargets && !nfcViewModel.scheduleStorageUnavailable }
    private var modeIndex: Int? { nfcViewModel.modes.firstIndex { $0.id == selectedModeResolved?.id } }
    private var light: Color { modeIndex.map { HomeLight.color($0) } ?? .gray }
    private let field = Color(white: 0.165)

    // Keep Save reachable when the keyboard or large text leaves little room for the form.
    private var scrollSummary: Bool {
        editingName || typeSize.isAccessibilitySize || verticalSize == .compact
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        details
                        VStack(alignment: .leading, spacing: 8) {
                            Text(selectedWeekdays.isEmpty ? "One-time schedule" : "Repeat")
                                .font(.subheadline)
                                .foregroundStyle(Color(white: 0.76))
                            RepeatWeekdayPicker(selected: $selectedWeekdays)
                        }
                        datePickers
                        if scrollSummary { summary }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 20)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                .background {
                    if let modeIndex {
                        ModeLightSurface(index: modeIndex, compact: false)
                    } else {
                        Color(white: 0.115)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
                .padding(.horizontal, 8)

                VStack(spacing: 10) {
                    if nfcViewModel.scheduleStorageUnavailable {
                        ScheduleReadFailure()
                    } else if !scrollSummary {
                        summary
                    }
                    Button("Save schedule", action: save)
                        .buttonStyle(JNPrimaryButton())
                        .disabled(!canSave)
                        .opacity(canSave ? 1 : 0.45)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .background(Color(white: 0.043).ignoresSafeArea())
            .navigationTitle(editingSchedule == nil ? "New schedule" : "Edit schedule")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                        .tint(.white)
                }
            }
            .onAppear(perform: hydrate)
            .onChange(of: selectedWeekdays.isEmpty) { _, isOneTime in
                if isOneTime { refreshStart() }
            }
            .alert("Review the new start time", isPresented: $needsTimeReview) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("The previous time is too close or has passed. Check the new date and time before saving.")
            }
            .sheet(item: $modeToEdit) { mode in
                EditModeView(mode: mode)
            }
            .sheet(isPresented: $creatingMode, onDismiss: {
                if let first = nfcViewModel.modes.first { selectedModeId = first.id }
            }) {
                CreateModeView(isPresented: $creatingMode)
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var summary: some View {
        if let mode = selectedModeResolved {
            Text(verbatim: ScheduleEditorSummary.text(
                mode: mode.name, date: date, weekdays: selectedWeekdays,
                enabled: editingSchedule?.isEnabled ?? true
            ))
            .font(.subheadline)
            .foregroundStyle(Color(white: 0.84))
            .multilineTextAlignment(.center)
            .lineLimit(scrollSummary ? nil : 3)
            .truncationMode(.middle)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("schedule.summary")
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Schedule name").font(.subheadline).foregroundStyle(Color(white: 0.76))
            VStack(spacing: 0) {
                TextField("Schedule", text: $name)
                    .focused($editingName)
                    .accessibilityLabel("Schedule name")
                    .font(.headline)
                    .submitLabel(.done)
                    .tint(light.mix(with: .white, by: 0.35))
                    .frame(minHeight: 52)
                Divider()
                Menu {
                    ForEach(nfcViewModel.modes) { mode in
                        Button {
                            selectedModeId = mode.id
                        } label: {
                            if mode.id == selectedModeResolved?.id {
                                Label(mode.name, systemImage: "checkmark")
                            } else {
                                Text(mode.name)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 10) {
                        Text("Mode").foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        if modeIndex != nil {
                            Circle().fill(light).frame(width: 12, height: 12)
                                .shadow(color: light.opacity(0.7), radius: 5)
                        }
                        Text(selectedModeResolved?.name ?? "Select a mode")
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(nfcViewModel.modes.isEmpty)
            }
            .padding(.horizontal, 16)
            .background(field, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            if !hasTargets {
                Group {
                    if nfcViewModel.modes.isEmpty {
                        Button("Create a mode", systemImage: "plus") { creatingMode = true }
                    } else if let mode = selectedModeResolved {
                        Button("Edit mode to add apps or sites", systemImage: "pencil") {
                            modeToEdit = mode
                        }
                    } else {
                        Text("Choose a mode above to save this schedule.")
                    }
                }
                .buttonStyle(.plain)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.orange)
                .frame(minHeight: 44)
                .disabled(nfcViewModel.strictModeLocked)
            }
        }
    }

    private var datePickers: some View {
        VStack(alignment: .leading, spacing: 12) {
            if selectedWeekdays.isEmpty {
                DatePicker("Date", selection: Binding(
                    get: { date },
                    set: { date = timeWindow.validStart($0) }
                ), in: Calendar.current.startOfDay(for: timeWindow.earliest)..., displayedComponents: [.date])
                    .datePickerStyle(.compact)
                    .frame(minHeight: 44)
                Divider()
            }
            CustomTimePicker(date: $date, earliest: selectedWeekdays.isEmpty ? timeWindow.earliest : nil)
        }
        .padding(16)
        .background(field, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Actions
    private func save() {
        guard canSave, let mode = selectedModeResolved else { return }
        // A draft can stay open through a clock change, or while editing a mode.
        // Never save a different start than the one the user just reviewed.
        if selectedWeekdays.isEmpty && !refreshStart() {
            needsTimeReview = true
            return
        }

        let isEnabled = editingSchedule?.isEnabled ?? true

        let schedule = Schedule(
            id: editingSchedule?.id ?? UUID(),
            name: name.isEmpty ? "Schedule" : name,
            modeId: mode.id,
            date: date,
            repeatWeekdays: Array(selectedWeekdays.sorted()),
            isEnabled: isEnabled,
            lastFireDate: editingSchedule?.lastFireDate
        )

        if editingSchedule == nil {
            nfcViewModel.addSchedule(schedule)
            if !nfcViewModel.scheduleStorageUnavailable {
                Analytics.capture("schedule_created", props: [
                    "source": initialDraft == nil ? "schedules" : "session_complete",
                    "recurring": !schedule.repeatWeekdays.isEmpty
                ])
            }
        } else {
            nfcViewModel.updateSchedule(schedule)
        }

        if !nfcViewModel.scheduleStorageUnavailable { dismiss() }
    }


    private func hydrate() {
        // Returning from a mode repair must preserve the unsaved date, weekdays and name.
        guard !didHydrate else { return }
        didHydrate = true
        if let s = editingSchedule ?? initialDraft {
            name = s.name
            date = Calendar.current.dateInterval(of: .minute, for: s.date)?.start ?? s.date
            selectedWeekdays = Set(s.repeatWeekdays)
            selectedModeId = s.modeId
        } else {
            selectedModeId = nfcViewModel.selectedMode?.id
        }
        if selectedWeekdays.isEmpty { refreshStart() }
    }

    @discardableResult
    private func refreshStart() -> Bool {
        let window = ScheduleEditorTime()
        timeWindow = window
        let start = window.validStart(date)
        guard start != date else { return true }
        date = start
        return false
    }
}

/// One local five-minute grid for the wheels, preview, Save and re-enabling.
struct ScheduleEditorTime {
    static let step = 5
    let earliest: Date
    private let calendar: Calendar

    init(now: Date = Date(), calendar: Calendar = .current) {
        self.calendar = calendar
        // Leave a second for the debounced handoff to Device Activity.
        let cutoff = now.addingTimeInterval(DeviceActivityBridge.minLeadSeconds + 1)
        let minute = calendar.dateInterval(of: .minute, for: cutoff)?.start ?? cutoff
        let remainder = calendar.component(.minute, from: minute) % Self.step
        let advance = remainder == 0 && minute == cutoff ? 0 : Self.step - remainder
        earliest = minute.addingTimeInterval(TimeInterval(advance * 60))
    }

    func validStart(_ proposed: Date) -> Date {
        let minute = calendar.dateInterval(of: .minute, for: proposed)?.start ?? proposed
        return max(minute, earliest)
    }
}

/// Describes the draft in local time. Device Activity decides the next actual start.
enum ScheduleEditorSummary {
    static func text(mode: String, date: Date, weekdays: Set<Weekday>, enabled: Bool,
                     locale: Locale = .current, calendar: Calendar = .current) -> String {
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale,
                                                   calendar: calendar, timeZone: calendar.timeZone))
        let days = ScheduleDays.order.filter(weekdays.contains)
        let when: String
        switch days {
        case []:
            when = date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale,
                                                    calendar: calendar, timeZone: calendar.timeZone))
        case [2, 3, 4, 5, 6]: when = "weekdays"
        case [7, 1]: when = "weekends"
        case ScheduleDays.order: when = "every day"
        default:
            if days.count == 1, let day = days.first {
                when = "every \(ScheduleDays.names[day])"
            } else {
                when = ScheduleDays.label(weekdays)
            }
        }
        let description = "\(mode) is set for \(when) at \(time)."
        return enabled ? description : description + " This schedule is off."
    }
}


// Keep the wheels bound to the same date as the preview. Two independent wheel
// states can otherwise write a stale hour back while the date moves past midnight.
private struct CustomTimePicker: View {
    @Binding var date: Date
    let earliest: Date?
    private let calendar = Calendar.current

    private var startOnDay: Date? {
        guard let earliest, calendar.isDate(date, inSameDayAs: earliest) else { return nil }
        return earliest
    }

    private var firstHour: Int {
        startOnDay.map { calendar.component(.hour, from: $0) } ?? 0
    }

    private var minutes: [Int] {
        let start = startOnDay.flatMap {
            calendar.isDate(date, equalTo: $0, toGranularity: .hour) ? calendar.component(.minute, from: $0) : nil
        } ?? 0
        var options = Array(stride(from: start, to: 60, by: ScheduleEditorTime.step))
        // Preserve the exact minute on an existing schedule predating the grid.
        let current = calendar.component(.minute, from: date)
        if !options.contains(current) {
            options.append(current)
            options.sort()
        }
        return options
    }

    private func selection(_ unit: Calendar.Component) -> Binding<Int> {
        Binding(get: { calendar.component(unit, from: date) }, set: { value in
            var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            parts.setValue(value, for: unit)
            guard let proposed = calendar.date(from: parts) else { return }
            date = max(earliest ?? proposed, proposed)
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Start time").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Text(date, style: .time)
                    .font(ZapTimerFont.font(size: 36))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }

            HStack(spacing: 0) {
                // HOURS
                Picker(selection: selection(.hour), label: Text("Hour")) {
                    ForEach(Array(firstHour...23), id: \.self) { h in
                        Text(String(format: "%02d", h)).tag(h)
                    }
                }
                .pickerStyle(.wheel)
                .frame(maxWidth: .infinity)
                .frame(height: 148)
                .clipped()
                .accessibilityLabel("Hour")

                Text(":")
                    .font(.title3)
                    .monospacedDigit()
                    .frame(width: 16)

                // MINUTES
                Picker(selection: selection(.minute), label: Text("Minute")) {
                    ForEach(minutes, id: \.self) { m in
                        Text(String(format: "%02d", m)).tag(m)
                    }
                }
                .pickerStyle(.wheel)
                .frame(maxWidth: .infinity)
                .frame(height: 148)
                .clipped()
                .accessibilityLabel("Minute")
            }
        }
    }
}

// MARK: - RepeatWeekdayPicker
private struct RepeatWeekdayPicker: View {
    @Binding var selected: Set<Weekday>

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let count = typeSize.isAccessibilitySize ? 4 : 7
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: count)
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(ScheduleDays.order, id: \.self) { day in
                let isOn = selected.contains(day)
                let name = ScheduleDays.names[day]
                Button {
                    if isOn { selected.remove(day) } else { selected.insert(day) }
                } label: {
                    Text(String(name.prefix(1)))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(isOn ? Color.black : Color.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Circle().fill(isOn ? Color.white : Color(white: 0.16)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(name))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}
