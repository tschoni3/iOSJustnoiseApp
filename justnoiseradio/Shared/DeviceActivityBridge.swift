//
//  DeviceActivityBridge.swift
//
import Foundation
import DeviceActivity
import OSLog

// MARK: - Loggers
private let BRIDGE_LOG = Logger(subsystem: "com.stilltschoni.justnoiseradioapp", category: "bridge")
private let SCHED      = Logger(subsystem: "com.stilltschoni.justnoiseradioapp", category: "schedule.arm")

enum DeviceActivityBridge {

    // MARK: - Coalescing / State
    private static let queueSpecificKey = DispatchSpecificKey<UInt8>()
    private static let queue: DispatchQueue = {
        let queue = DispatchQueue(label: "devactivity.rearm", qos: .userInitiated)
        queue.setSpecific(key: queueSpecificKey, value: 1)
        return queue
    }()
    private static var pendingWork: DispatchWorkItem?
    private static var accountBoundaryGeneration: UInt64 = 0
    private static var isAccountDeletionQuiesced = false

    /// Prevent a debounced schedule write from re-arming monitoring after account deletion
    /// has already begun. Waiting on the serial queue also lets any in-flight rebalance finish
    /// before the cleanup allowlist removes its app-group state.
    static func quiesceForAccountDeletion() {
        // Establish the cross-process fail-closed boundary first. A monitor callback
        // already in flight will observe this before its next mutation and self-clear.
        let suite = JNShared.suite
        AccountDeletionDeviceActivitySentinel(defaults: suite).establish()
        ScheduledStartUpload.shared.purge()

        withQueueState {
            isAccountDeletionQuiesced = true
            accountBoundaryGeneration &+= 1
            pendingWork?.cancel()
            pendingWork = nil
        }
        DeviceActivityCenter().stopMonitoring([JNActivityName.interval])
    }

    /// A deleted account stays unable to re-arm schedules for the remainder of its session.
    /// A later authenticated container explicitly opens a fresh process boundary.
    static func resumeAfterAccountSignIn() {
        withQueueState {
            let suite = JNShared.suite
            AccountDeletionDeviceActivitySentinel(defaults: suite)
                .clearForAuthenticatedResume()
            isAccountDeletionQuiesced = false
        }
    }

    private static var accountBoundaryIsQuiesced: Bool {
        isAccountDeletionQuiesced
            || JNShared.suite.bool(forKey: SharedKeys.accountDeletionQuiescenceKey)
    }

    private static func withQueueState(_ operation: () -> Void) {
        if DispatchQueue.getSpecific(key: queueSpecificKey) != nil {
            operation()
        } else {
            queue.sync(execute: operation)
        }
    }

    /// Minimum seconds the start time must be in the future to avoid framework flakiness
    static let minLeadSeconds: TimeInterval = 90

    // MARK: Next fire calculation (with lead-time guard)
    static func nextFireDate(
        for schedule: Schedule, now: Date, calendar: Calendar = .current, registeredIn suite: UserDefaults? = nil
    ) -> Date? {
        if !schedule.repeatWeekdays.isEmpty {
            return nextRepeat(for: schedule, now: now, calendar: calendar, registeredIn: suite)?.fire
        }

        // A one-off expires at its selected minute, even when re-enabled on a later day.
        guard let candidate = calendar.dateInterval(of: .minute, for: schedule.date)?.start,
              candidate > now else { return nil }
        let earliest = now.addingTimeInterval(minLeadSeconds)
        if candidate >= earliest { return candidate }
        if let suite, registrationMatches(schedule, fire: candidate, in: suite) { return candidate }
        guard let minute = calendar.dateInterval(of: .minute, for: earliest) else { return nil }
        let rounded = earliest == minute.start ? minute.start : minute.end
        return calendar.isDate(rounded, inSameDayAs: candidate) ? rounded : nil
    }

    // A repeating Device Activity interval uses the same clock time on every day.
    // Rounding just the first occurrence would also move all later starts.
    static func nextRepeat(
        for schedule: Schedule, now: Date, calendar: Calendar, registeredIn suite: UserDefaults?,
        leadTime: TimeInterval = minLeadSeconds
    ) -> (fire: Date, skipped: Bool)? {
        let earliest = now.addingTimeInterval(leadTime)
        let allowed = Set(schedule.repeatWeekdays)
        let hour = calendar.component(.hour, from: schedule.date)
        let minute = calendar.component(.minute, from: schedule.date)
        var skipped = false
        // A close midnight can put the next match eight dates away. Allow one
        // more week if that local minute does not exist on a spring clock change.
        for offset in 0...15 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: now),
                  allowed.contains(calendar.component(.weekday, from: day)),
                  let candidate = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                  candidate > now else { continue }
            guard calendar.isDate(candidate, inSameDayAs: day),
                  calendar.component(.hour, from: candidate) == hour,
                  calendar.component(.minute, from: candidate) == minute else {
                skipped = true
                continue
            }
            if candidate < earliest,
               suite.map({ registrationMatches(schedule, fire: candidate, in: $0) }) != true {
                skipped = true
                continue
            }
            return (candidate, skipped)
        }
        return nil
    }

    // MARK: Low-level arming (no stop here; caller decides)
    static func monitoringSchedule(
        fire: Date, repeating: Bool, calendar: Calendar = .current
    ) -> DeviceActivitySchedule {
        // A clock-only one-off can be consumed before its chosen day. Keep the entire
        // delivery window, including the next day's date when it crosses midnight.
        let fields: Set<Calendar.Component> = repeating
            ? [.hour, .minute, .second]
            : [.year, .month, .day, .hour, .minute, .second]
        return DeviceActivitySchedule(
            intervalStart: calendar.dateComponents(fields, from: fire),
            intervalEnd: calendar.dateComponents(fields, from: fire.addingTimeInterval(20 * 60)),
            repeats: repeating
        )
    }

    private static func sync(schedule: Schedule, allModes: [Mode], fire: Date) {
        guard accountBoundaryIsQuiesced == false else {
            BRIDGE_LOG.info("ARM ⏸️ account deletion boundary is quiesced")
            return
        }

        let center = DeviceActivityCenter()

        let fireEpoch = Int(fire.timeIntervalSince1970)

        guard let mode = allModes.first(where: { $0.id == schedule.modeId }),
              mode.selectedApps.hasBlockingTargets,
              let data = try? JSONEncoder().encode(mode.selectedApps) else {
            clearArmMarkersAndStop()
            return
        }
        let suite = JNShared.suite
        let armed = FocusSessionTransition.coordinated(in: suite) {
            guard FocusSessionTransition.canStart(in: suite) else { return false }
            suite.set(fireEpoch, forKey: SharedKeys.plannedStartKey)
            suite.set(schedule.repeatWeekdays, forKey: SharedKeys.allowedWeekdaysKey)
            suite.set(schedule.id.uuidString, forKey: SharedKeys.activeScheduleIdKey)
            suite.set(data, forKey: SharedKeys.selectionDataKey)
            suite.set(mode.id.uuidString, forKey: SharedKeys.activeModeIdKey)
            return true
        }
        guard armed else { return }

        guard accountBoundaryIsQuiesced == false else {
            clearArmMarkersAndStop()
            return
        }

        let interval = monitoringSchedule(fire: fire, repeating: !schedule.repeatWeekdays.isEmpty)
        do {
            guard accountBoundaryIsQuiesced == false else {
                clearArmMarkersAndStop()
                return
            }
            try center.startMonitoring(JNActivityName.interval, during: interval)
            SCHED.info("ARM ✅ fire=\(fire.timeIntervalSince1970, privacy: .public) repeats=\(interval.repeats)")
        } catch {
            clearArmMarkersAndStop()
            BRIDGE_LOG.error("ARM ❌ \(String(describing: error), privacy: .public)")
        }
    }


    private static func clearArmMarkersAndStop() {
        let center = DeviceActivityCenter()
        center.stopMonitoring([JNActivityName.interval])

        let suite = JNShared.suite
        clearArmMarkers(in: suite)
        suite.synchronize()
    }

    private static func clearArmMarkers(in suite: UserDefaults) {
        suite.removeObject(forKey: SharedKeys.plannedStartKey)
        suite.removeObject(forKey: SharedKeys.activeScheduleIdKey)
        suite.removeObject(forKey: SharedKeys.allowedWeekdaysKey)
        suite.removeObject(forKey: SharedKeys.lastApplyEpochKey)
    }

    // MARK: - Coordinator: pick & arm the earliest upcoming enabled schedule
    private static func pickEarliestEnabled(
        _ schedules: [Schedule],
        allModes: [Mode],
        now: Date,
        registeredIn suite: UserDefaults
    ) -> (schedule: Schedule, fire: Date)? {
        var modeTargetValidity: [UUID: Bool] = [:]
        for mode in allModes {
            modeTargetValidity[mode.id] = mode.selectedApps.hasBlockingTargets
        }
        let enabled = schedules.filter { schedule in
            let targetSelectionValid = modeTargetValidity[schedule.modeId]
            return PortableScheduleRules.evaluate(
                isEnabled: schedule.isEnabled,
                modeResolvable: targetSelectionValid != nil,
                targetSelectionValid: targetSelectionValid ?? false,
                kind: schedule.repeatWeekdays.isEmpty ? .oneTime : .repeating
            ).isEligible
        }
        guard !enabled.isEmpty else { return nil }
        var best: (Schedule, Date)? = nil
        for s in enabled {
            guard let f = nextFireDate(for: s, now: now, registeredIn: suite) else { continue }
            if let cur = best {
                if f < cur.1 { best = (s, f) }
            } else {
                best = (s, f)
            }
        }
        return best
    }

    /// Coalesced, idempotent rebalance. Safe to call many times; it will arm at most once.
    static func rebalanceArming(schedules: [Schedule], allModes: [Mode], isSessionRunning: Bool? = nil) {
        let running = StrictMode.sessionRunning(in: JNShared.suite, local: isSessionRunning == true)
        if running {
            BRIDGE_LOG.info("REBALANCE ⏸️ session active → skip arming")
            return
        }

        // Debounce rapid callers (unchanged)
        queue.async {
            guard accountBoundaryIsQuiesced == false else {
                BRIDGE_LOG.info("REBALANCE ⏸️ account deletion boundary is quiesced")
                return
            }

            let generation = accountBoundaryGeneration
            pendingWork?.cancel()
            let work = DispatchWorkItem {
                guard accountBoundaryIsQuiesced == false,
                      generation == accountBoundaryGeneration else {
                    BRIDGE_LOG.info("REBALANCE ⏸️ stale account-boundary work discarded")
                    return
                }
                _rebalanceArmingCoalesced(schedules: schedules, allModes: allModes)
            }
            pendingWork = work
            queue.asyncAfter(deadline: .now() + 0.30, execute: work)
        }
    }

    /// The weekdays control both DeviceActivity's repeat flag and the extension's day filter.
    static func registrationMatches(_ schedule: Schedule, fire: Date, in suite: UserDefaults) -> Bool {
        guard suite.string(forKey: SharedKeys.activeScheduleIdKey) == schedule.id.uuidString,
              suite.integer(forKey: SharedKeys.plannedStartKey) == Int(fire.timeIntervalSince1970),
              let weekdays = suite.array(forKey: SharedKeys.allowedWeekdaysKey) as? [Weekday] else { return false }
        return Set(weekdays) == Set(schedule.repeatWeekdays)
    }

    private static func _rebalanceArmingCoalesced(schedules: [Schedule], allModes: [Mode]) {
        guard accountBoundaryIsQuiesced == false else {
            BRIDGE_LOG.info("REBALANCE ⏸️ account deletion boundary is quiesced")
            return
        }

        let now = Date()
        let suite = JNShared.suite

        guard FocusSessionTransition.canStart(in: suite) else { return }

        // Pick candidate
        guard let pick = pickEarliestEnabled(schedules, allModes: allModes, now: now, registeredIn: suite) else {
            // Nothing to arm → ensure we’re stopped and cleared.
            clearArmMarkersAndStop()
            return
        }

        if registrationMatches(pick.schedule, fire: pick.fire, in: suite) {
            // 🔄 Refresh selection even when schedule/time didn't change
            if let mode = allModes.first(where: { $0.id == pick.schedule.modeId }) {
                let currentModeId = suite.string(forKey: SharedKeys.activeModeIdKey)
                var needsUpdate = (currentModeId != mode.id.uuidString)

                if let newData = try? JSONEncoder().encode(mode.selectedApps) {
                    let oldData = suite.data(forKey: SharedKeys.selectionDataKey)
                    if oldData != newData { needsUpdate = true }
                    if needsUpdate {
                        guard accountBoundaryIsQuiesced == false else { return }
                        FocusSessionTransition.coordinated(in: suite) {
                            guard FocusSessionTransition.canStart(in: suite),
                                  registrationMatches(pick.schedule, fire: pick.fire, in: suite) else { return }
                            suite.set(newData, forKey: SharedKeys.selectionDataKey)
                            suite.set(mode.id.uuidString, forKey: SharedKeys.activeModeIdKey)
                        }
                        guard accountBoundaryIsQuiesced == false else {
                            clearArmMarkersAndStop()
                            return
                        }
                        SCHED.info("REBALANCE 🔄 refreshed selection for unchanged schedule/time")
                    }
                }
            }

            return
        }

        // Only stop when we actually need to switch/update.
        let center = DeviceActivityCenter()
        center.stopMonitoring([JNActivityName.interval])

        // Arm with the computed fire (respecting minLeadSeconds).
        sync(schedule: pick.schedule, allModes: allModes, fire: pick.fire)
    }

    // MARK: Manual stop for a specific schedule (used when explicitly disabling)
    static func stop(scheduleId: UUID) {
        stop(scheduleId: scheduleId, in: JNShared.suite) {
            DeviceActivityCenter().stopMonitoring([JNActivityName.interval])
        }
    }

    static func stop(scheduleId: UUID, in suite: UserDefaults, stopMonitoring: () -> Void) {
        // Check the ID on the same queue that can replace the single registration.
        withQueueState {
            guard suite.string(forKey: SharedKeys.activeScheduleIdKey) == scheduleId.uuidString else { return }
            // Device Activity can call the extension. Never hold the session lock across this call.
            stopMonitoring()
            FocusSessionTransition.coordinated(in: suite) {
                guard suite.string(forKey: SharedKeys.activeScheduleIdKey) == scheduleId.uuidString else { return }
                clearArmMarkers(in: suite)
                // A manual session may be using the same mode slot while an alarm is armed.
                guard !suite.bool(forKey: SharedKeys.isAppsBlockedKey) else { return }
                suite.removeObject(forKey: SharedKeys.selectionDataKey)
                suite.removeObject(forKey: SharedKeys.activeModeIdKey)
            }
            BRIDGE_LOG.info("DISARM schedule=\(scheduleId.uuidString, privacy: .public)")
        }
    }
}
