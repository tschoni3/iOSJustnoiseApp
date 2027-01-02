// SharedKeys.swift  (App ✅, Extension ✅)
import Foundation
import DeviceActivity
import Darwin

enum SharedKeys {
    static let appGroupID           = "group.stilltschoni.Noise"

    // 🔗 Cross-process (App ↔ Extension)
    static let runtimeOwnerKey      = "jn.focus.runtimeOwner.v1"
    static let selectionDataKey     = "jn_active_selection_data"
    static let activeModeIdKey      = "activeModeId"
    static let activeScheduleIdKey  = "activeScheduleId"
    static let strictModeKey = "jn_strict_mode_v1"
    static let isAppsBlockedKey     = "isAppsBlocked"
    static let sessionStartKey      = "sessionStartDate"
    static let plannedStartKey      = "jn_planned_start_epoch"
    static let lastApplyEpochKey    = "jn_last_apply_epoch"
    static let allowedWeekdaysKey   = "jn_allowed_wd"
    static let preferredModeIdKey   = "jn_preferred_mode_id" // ✅ NEW
    /// Cross-process fail-closed latch for the account-deletion boundary. The app sets
    /// this before stopping monitoring and keeps it set until a later authenticated
    /// account explicitly resumes scheduling.
    static let accountDeletionQuiescenceKey = "jn_account_deletion_quiesced_v1"


    // ✅ NEW: fired markers (extension writes, app consumes)
    static let lastFiredScheduleIdKey = "jn_last_fired_schedule_id"
    static let lastFiredEpochKey      = "jn_last_fired_epoch"
    
    static let lastEndedScheduleIdKey = "jn_last_ended_schedule_id"
    static let lastEndedEpochKey      = "jn_last_ended_epoch"
    static let shieldOwnerKey = "jn_shield_owner"  // "app" | "ext" | nil
    static let activeSessionIdKey = "jn_active_session_id_v1"


    // 💡 App-only (local persistence)
    static let activationKey        = "isActivated"
    static let emergencyUnzapKey    = "emergencyUnzapCount"
    static let allSchedulesKey      = "jn_all_schedules_data"
    static let legacySchedulesKey   = "schedules"

    /// Account-owned app-group state that may be removed while the deletion sentinel
    /// itself remains installed. Shared by the app cleaner and monitor extension so a
    /// late extension callback can self-clear without restoring deleted-account state.
    static let accountOwnedTransientKeys: Set<String> = [
        selectionDataKey,
        activeModeIdKey,
        activeScheduleIdKey,
        isAppsBlockedKey,
        sessionStartKey,
        plannedStartKey,
        lastApplyEpochKey,
        allowedWeekdaysKey,
        preferredModeIdKey,
        ScheduledStartQueue.configKey,
        ScheduledStartQueue.occurrenceKey,
        lastFiredScheduleIdKey,
        lastFiredEpochKey,
        lastEndedScheduleIdKey,
        lastEndedEpochKey,
        shieldOwnerKey,
        allSchedulesKey,
        activeSessionIdKey,
    ]
}

enum JNActivityName {
    static let interval = DeviceActivityName("jn.interval")
}

struct JNShared {
    static var suite: UserDefaults { UserDefaults(suiteName: SharedKeys.appGroupID)! }
}

enum StrictMode {
    static func sessionRunning(in defaults: UserDefaults, local: Bool = false) -> Bool {
        local || defaults.bool(forKey: SharedKeys.isAppsBlockedKey)
    }

    static func locked(in defaults: UserDefaults, local: Bool = false) -> Bool {
        defaults.bool(forKey: SharedKeys.strictModeKey) && sessionRunning(in: defaults, local: local)
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool, in defaults: UserDefaults, local: Bool) -> Bool {
        FocusSessionTransition.coordinated(in: defaults) {
            guard FocusSessionTransition.canStart(in: defaults, local: local) else { return false }
            defaults.set(enabled, forKey: SharedKeys.strictModeKey)
            return true
        }
    }

    static func removalRestriction(in defaults: UserDefaults) -> Bool? {
        defaults.bool(forKey: SharedKeys.strictModeKey) ? true : nil
    }
}


/// Only the app and its monitor mutate the running session. Serialise their
/// short read/modify/write sections, never DeviceActivityCenter or network calls.
enum FocusSessionTransition {
    static func coordinated<T>(in defaults: UserDefaults, _ body: () -> T) -> T {
        let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: SharedKeys.appGroupID)
        let fd = directory.map {
            Darwin.open($0.appendingPathComponent(".focus-transition").path, O_CREAT | O_RDWR | O_EXLOCK | O_CLOEXEC, mode_t(0o600))
        } ?? -1
        // Recovery must remain usable even if protected files are unavailable.
        defer { if fd >= 0 { Darwin.close(fd) } }
        defaults.synchronize()
        defer { defaults.synchronize() }
        return body()
    }

    static func canStart(in defaults: UserDefaults, local: Bool = false) -> Bool {
        !defaults.bool(forKey: SharedKeys.accountDeletionQuiescenceKey)
            && !StrictMode.sessionRunning(in: defaults, local: local)
    }

    static func canDeliver(in defaults: UserDefaults, planned: Int, scheduleID: String, now: Date) -> Bool {
        // A pre-upgrade monitor can wake before the app has opened an account.
        guard canStart(in: defaults),
              let owner = defaults.string(forKey: SharedKeys.runtimeOwnerKey), UUID(uuidString: owner) != nil,
              planned > 0, defaults.integer(forKey: SharedKeys.plannedStartKey) == planned,
              defaults.string(forKey: SharedKeys.activeScheduleIdKey) == scheduleID else { return false }
        let last = defaults.integer(forKey: SharedKeys.lastApplyEpochKey)
        guard last > 0, last >= planned - 2 else { return true }
        let recurring = !(defaults.array(forKey: SharedKeys.allowedWeekdaysKey) ?? []).isEmpty
        return recurring && !Calendar.current.isDate(Date(timeIntervalSince1970: TimeInterval(last)), inSameDayAs: now)
    }
}
