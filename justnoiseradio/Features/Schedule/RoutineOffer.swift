import Foundation

/// An offer belongs to one just-completed session. It never writes a schedule.
struct RoutineOffer: Equatable {
    let owner: UUID
    let modeID: UUID
    let sessionID: UUID
    let suggestion: RoutineSuggestion

    init?(owner: UUID, modeID: UUID, current: Session, history: [Session], now: Date = Date()) {
        guard current.modeID == modeID, history.last == current,
              let suggestion = RoutineSuggestion.match(current: current, history: history, now: now)
        else { return nil }
        self.owner = owner
        self.modeID = modeID
        self.sessionID = current.id
        self.suggestion = suggestion
    }

    func isCurrent(owner: UUID, history: [Session], now: Date) -> Bool {
        guard self.owner == owner, let current = history.last, current.id == sessionID,
              current.modeID == modeID,
              let match = RoutineSuggestion.match(current: current, history: history, now: now)
        else { return false }
        // The editor can cross midnight. Only the local clock time is significant.
        let calendar = Calendar.current
        return calendar.dateComponents([.hour, .minute], from: match.time)
            == calendar.dateComponents([.hour, .minute], from: suggestion.time)
    }

    func explanation(modeName: String, calendar: Calendar = .current) -> String {
        let hour = calendar.component(.hour, from: suggestion.time)
        let unit = hour >= 20 || hour < 5 ? "nights" : "days"
        return "You started \(modeName) around this time on \(suggestion.days) \(unit) in the past week."
    }
}

extension FocusWorkspace {
    private var dismissalKey: String { key("routineDismissals.v1") }

    func pausedOffers(for modeID: UUID, now: Date = Date(), local: UserDefaults = .standard) -> Bool {
        guard let until = local.dictionary(forKey: dismissalKey)?[modeID.uuidString] as? Date else { return false }
        return now < until
    }

    func pauseOffers(for modeID: UUID, now: Date = Date(), local: UserDefaults = .standard) {
        var pauses = (local.dictionary(forKey: dismissalKey) as? [String: Date] ?? [:]).filter { $0.value > now }
        pauses[modeID.uuidString] = Calendar.current.date(byAdding: .day, value: 7, to: now)
        local.set(pauses, forKey: dismissalKey)
    }

    func clearOfferPauses(from local: UserDefaults) {
        local.removeObject(forKey: dismissalKey)
    }
}

/// The completion card can offer one draft. A repeat takes precedence over tomorrow.
struct CompletionSchedulePrompt {
    let draft: Schedule
    let routine: RoutineOffer?

    @MainActor
    init?(model: NFCViewModel, candidate: Session?, duration: TimeInterval, emergency: Bool,
          now: Date = Date(), local: UserDefaults = .standard) {
        guard !emergency, duration >= RoutineSuggestion.minimumDuration,
              !model.isAppsBlocked, !model.scheduleStorageUnavailable, let owner = model.historyOwner,
              let id = model.selectedMode?.id, let mode = model.schedulableMode(id: id),
              !FirstFocusSetup.isReviewMode(mode),
              !FocusWorkspace(owner: owner).pausedOffers(for: id, now: now, local: local),
              !model.schedules.contains(where: { $0.modeId == id && $0.isUpcoming(at: now) })
        else { return nil }

        routine = candidate.flatMap {
            RoutineOffer(owner: owner, modeID: id, current: $0, history: model.sessionHistory, now: now)
        }
        guard let date = routine?.suggestion.time ?? Self.tomorrow(
            start: candidate?.startDate ?? now.addingTimeInterval(-duration), now: now
        ) else { return nil }
        draft = Schedule(name: mode.name, modeId: id, date: date)
    }

    private static func tomorrow(start: Date, now: Date, calendar: Calendar = .current) -> Date? {
        guard let day = calendar.date(byAdding: .day, value: 1, to: now) else { return nil }
        let minutes = calendar.component(.minute, from: start)
        return calendar.date(bySettingHour: calendar.component(.hour, from: start),
                             minute: minutes - minutes % ScheduleEditorTime.step, second: 0, of: day)
    }

    /// "Not now" and a swipe dismiss the card. Closing just the editor keeps the offer available.
    func dismiss(in model: NFCViewModel, now: Date = Date(), local: UserDefaults = .standard) {
        guard let routine, model.historyOwner == routine.owner,
              !model.schedules.contains(where: { $0.modeId == routine.modeID && $0.isUpcoming(at: now) })
        else { return }
        FocusWorkspace(owner: routine.owner).pauseOffers(for: routine.modeID, now: now, local: local)
    }
}
