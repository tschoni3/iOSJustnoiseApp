import Foundation

/// A linked editor always acts on the saved mode, independent of Home or unsaved mode edits.
enum ScheduleEditorContext: Equatable {
    case schedules
    case mode(UUID)
    case sessionComplete(UUID)
    case routine(RoutineOffer)

    var pinnedModeID: UUID? {
        switch self {
        case .mode(let id): id
        case .routine(let offer): offer.modeID
        case .schedules, .sessionComplete: nil
        }
    }

    var source: String {
        switch self {
        case .schedules: "schedules"
        case .mode: "edit_mode"
        case .sessionComplete: "session_complete"
        case .routine: "routine_suggestion"
        }
    }

    var requiresWeekdays: Bool {
        if case .routine = self { return true }
        return false
    }

    func resolveMode(in model: NFCViewModel, selection: UUID?) -> Mode? {
        guard let id = pinnedModeID ?? selection else { return model.selectedMode }
        return model.modes.first { $0.id == id }
    }

    @MainActor
    func canChange(_ existing: Schedule?, owner: UUID?, in model: NFCViewModel) -> Bool {
        guard let owner, model.scheduleEditorOwner == owner else { return false }
        // An expired one-off can be opened as an enabled draft. Only compare stable IDs.
        guard let existing else { return true }
        return model.schedules.contains {
            $0.id == existing.id && $0.modeId == existing.modeId
                && (pinnedModeID == nil || pinnedModeID == $0.modeId)
        }
    }

    func allowsSave(modeID: UUID, weekdays: Set<Weekday>, owner: UUID,
                    history: [Session], schedules: [Schedule], now: Date = Date()) -> Bool {
        guard pinnedModeID == nil || pinnedModeID == modeID else { return false }
        switch self {
        case .routine(let offer):
            guard !weekdays.isEmpty, weekdays.allSatisfy((1...7).contains),
                  offer.isCurrent(owner: owner, history: history, now: now) else { return false }
        case .sessionComplete(let suggestedMode):
            // The one-time editor also lets the user explicitly pick another mode.
            if modeID != suggestedMode { return true }
        case .schedules, .mode:
            return true
        }
        return !schedules.contains { $0.modeId == modeID && $0.isUpcoming(at: now) }
    }

    @MainActor
    func save(_ schedule: Schedule, replacing existing: Schedule?, owner: UUID?, in model: NFCViewModel,
              onCreated: (String, Bool) -> Void) -> Bool {
        guard let owner, canChange(existing, owner: owner, in: model),
              model.schedulableMode(id: schedule.modeId) != nil,
              allowsSave(modeID: schedule.modeId, weekdays: Set(schedule.repeatWeekdays), owner: owner,
                         history: model.sessionHistory, schedules: model.schedules) else { return false }
        if let existing {
            guard existing.id == schedule.id else { return false }
            model.updateSchedule(schedule)
        } else {
            guard !model.schedules.contains(where: { $0.id == schedule.id }) else { return false }
            model.addSchedule(schedule)
        }
        guard !model.scheduleStorageUnavailable, model.schedules.contains(schedule) else { return false }
        if existing == nil { onCreated(source, !schedule.repeatWeekdays.isEmpty) }
        return true
    }
}
