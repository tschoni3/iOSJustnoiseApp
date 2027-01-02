// DeviceActivityMonitorExtension.swift
import DeviceActivity
import ManagedSettings
import Foundation
import FamilyControls
import OSLog

private let LOG = Logger(subsystem: "com.stilltschoni.justnoiseradioapp", category: "schedule.monitor")

final class DeviceActivityMonitorExtension: DeviceActivityMonitor {
    private let store = ManagedSettingsStore()

    private func clearAllShields() {
        store.application.denyAppRemoval = nil
        store.shield.applications = nil
        store.shield.applicationCategories = nil
        store.shield.webDomains = nil
        store.shield.webDomainCategories = nil
    }

    private func deletionGate(for defaults: UserDefaults) -> AccountDeletionDeviceActivityGate {
        AccountDeletionDeviceActivityGate(defaults: defaults) {
            self.clearAllShields()
        }
    }

    override func intervalDidStart(for activity: DeviceActivityName) {
        guard activity == JNActivityName.interval else { return }
        guard let ud = UserDefaults(suiteName: SharedKeys.appGroupID) else { return }
        let gate = deletionGate(for: ud)
        guard gate.continueIfActive() else {
            LOG.info("intervalDidStart: account deletion boundary is quiesced")
            return
        }

        let now = Date()

        // Planned start must exist and must not be in the future (allow tiny skew)
        let plannedEpoch = ud.integer(forKey: SharedKeys.plannedStartKey)
        guard plannedEpoch > 0 else {
            LOG.error("plannedStart missing → skip")
            return
        }
        let planned = Date(timeIntervalSince1970: TimeInterval(plannedEpoch))
        let skewAllowance: TimeInterval = 2
        guard now.addingTimeInterval(skewAllowance) >= planned else {
            LOG.info("Woke early (now=\(now.timeIntervalSince1970, privacy: .public), planned=\(planned.timeIntervalSince1970, privacy: .public)) → skip")
            return
        }

        // Only run on allowed weekdays (if provided)
        if let allowed = ud.array(forKey: SharedKeys.allowedWeekdaysKey) as? [Int], !allowed.isEmpty {
            let wd = Calendar.current.component(.weekday, from: now) // 1=Sun ... 7=Sat
            if allowed.contains(wd) == false {
                LOG.info("Weekday \(wd) not allowed → skip shielding")
                return
            }
        }

        guard let scheduleID = ud.string(forKey: SharedKeys.activeScheduleIdKey) else { return }
        let recurring = !(ud.array(forKey: SharedKeys.allowedWeekdaysKey) ?? []).isEmpty
        let applied = FocusSessionTransition.coordinated(in: ud) {
            guard FocusSessionTransition.canDeliver(in: ud, planned: plannedEpoch, scheduleID: scheduleID, now: now),
                  let data = ud.data(forKey: SharedKeys.selectionDataKey),
                  let sel = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data),
                  !sel.applicationTokens.isEmpty || !sel.categoryTokens.isEmpty || !sel.webDomainTokens.isEmpty,
                  ud.string(forKey: SharedKeys.activeModeIdKey) != nil else { return false }

            // Publish recovery information before placing restrictions. A queued
            // shield write could otherwise run after an immediate Emergency Unzap.
            return gate.performMutationIfActive {
                let timestamp = Int(now.timeIntervalSince1970)
                // A scheduled start must never inherit a manual session's identity.
                ud.removeObject(forKey: SharedKeys.activeSessionIdKey)
                ud.set("ext", forKey: SharedKeys.shieldOwnerKey)
                ud.set(now, forKey: SharedKeys.sessionStartKey)
                ud.set(timestamp, forKey: SharedKeys.lastApplyEpochKey)
                ud.set(scheduleID, forKey: SharedKeys.lastFiredScheduleIdKey)
                ud.set(timestamp, forKey: SharedKeys.lastFiredEpochKey)
                ud.set(true, forKey: SharedKeys.isAppsBlockedKey)
                ud.synchronize()
                self.store.application.denyAppRemoval = StrictMode.removalRestriction(in: ud)
                self.store.shield.applications = sel.applicationTokens
                self.store.shield.applicationCategories = .specific(sel.categoryTokens, except: [])
                self.store.shield.webDomains = sel.webDomainTokens
                self.store.shield.webDomainCategories = .specific(sel.categoryTokens, except: [])
            }
        }
        guard applied, gate.continueIfActive() else { return }
        ScheduledStartUpload.shared.start(schedule: scheduleID, planned: plannedEpoch,
                                         recurring: recurring, now: now)
        LOG.info("Applied shields at now=\(now.timeIntervalSince1970, privacy: .public)")
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        guard activity == JNActivityName.interval else { return }
        guard let ud = UserDefaults(suiteName: SharedKeys.appGroupID) else { return }
        let gate = deletionGate(for: ud)
        guard gate.continueIfActive() else {
            LOG.info("intervalDidEnd: account deletion boundary is quiesced")
            return
        }

        // A monitor window is only a delivery mechanism. Even a session
        // missing its timestamp must stay recoverable through Unzap.
        FocusSessionTransition.coordinated(in: ud) {
            let now = Int(Date().timeIntervalSince1970)
            let planned = ud.integer(forKey: SharedKeys.plannedStartKey)
            guard planned > 0, planned <= now,
                  let id = ud.string(forKey: SharedKeys.activeScheduleIdKey) else { return }
            _ = gate.performMutationIfActive {
                ud.set(id, forKey: SharedKeys.lastEndedScheduleIdKey)
                ud.set(now, forKey: SharedKeys.lastEndedEpochKey)
                // Keep the schedule ID for the next repeating callback.
                if (ud.array(forKey: SharedKeys.allowedWeekdaysKey) ?? []).isEmpty {
                    ud.removeObject(forKey: SharedKeys.activeScheduleIdKey)
                    ud.removeObject(forKey: SharedKeys.plannedStartKey)
                    ud.removeObject(forKey: SharedKeys.allowedWeekdaysKey)
                    ud.removeObject(forKey: SharedKeys.lastApplyEpochKey)
                }
            }
        }
    }
}
