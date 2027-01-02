import Foundation

/// Only the current registration, shields and timer belong in the shared runtime.
/// Keep the durable setup of every signed-in account under separate keys.
struct FocusWorkspace {
    let owner: UUID
    static let runtimeOwnerKey = SharedKeys.runtimeOwnerKey
    static let migrationKey = "jn.focus.legacyMigration.v1"
    private static let migrationClaim = "jn.focus.legacyClaim.v1"
    private static let setupKeys = [
        "modes", "selectedModeID", "selectedModeName", FirstZapSession.key,
        FirstZapSession.modeKey, JNOnboarding.pendingKey
    ]

    func key(_ name: String) -> String {
        "jn.focus.v1." + owner.uuidString + "." + name
    }

    /// Only resume an interrupted account migration. An analytics ID, schedule
    /// uploader or history entry cannot establish who created device-wide modes.
    static func continuingOwner(cached: UUID?, scheduler: String?,
                                local: UserDefaults = .standard) -> UUID? {
        guard let cached, local.string(forKey: migrationClaim) == cached.uuidString,
              scheduler == nil || scheduler == cached.uuidString else { return nil }
        return cached
    }

    func remove(from local: UserDefaults, shared: UserDefaults) {
        clearOfferPauses(from: local)
        for name in Self.setupKeys { local.removeObject(forKey: key(name)) }
        shared.removeObject(forKey: key(SharedKeys.allSchedulesKey))
        if shared.string(forKey: Self.runtimeOwnerKey) == owner.uuidString {
            shared.removeObject(forKey: Self.runtimeOwnerKey)
        }
        if local.string(forKey: Self.migrationClaim) == owner.uuidString {
            local.set(true, forKey: Self.migrationKey)
            local.removeObject(forKey: Self.migrationClaim)
        }
    }

    // A flush result is not a receipt for a specific write. Validate each
    // property directly, keeping the original until the copy can be read.
    private static func writeVerified(_ value: Any, to defaults: UserDefaults, key: String) -> Bool {
        defaults.set(value, forKey: key)
        if let bytes = value as? Data { return defaults.data(forKey: key) == bytes }
        return (defaults.object(forKey: key) as? NSObject)?.isEqual(value) == true
    }

    private static func finishUpgrade(_ local: UserDefaults) -> Bool {
        guard writeVerified(true, to: local, key: migrationKey) else { return false }
        local.removeObject(forKey: migrationClaim)
        return true
    }

    /// The pre-upgrade data has no owner field. Only a continuing, independently
    /// corroborated login can inherit it. A later sign-in never claims it.
    static func prepareUpgrade(
        launchOwner: UUID?, signedIn: UUID?, local: UserDefaults, shared: UserDefaults
    ) -> Bool {
        if local.bool(forKey: migrationKey) { return true }
        let historyPrefix = "sessionHistory.v2."
        let knownOwners = Set(local.dictionaryRepresentation().keys.compactMap { key -> UUID? in
            guard key.hasPrefix(historyPrefix) else { return nil }
            return UUID(uuidString: String(key.dropFirst(historyPrefix.count)))
        })
        let runtimeOwner = shared.string(forKey: runtimeOwnerKey)
        let previousClaim = local.string(forKey: migrationClaim)
        guard let owner = launchOwner, owner == signedIn,
              knownOwners.isSubset(of: [owner]),
              runtimeOwner == nil || runtimeOwner == owner.uuidString,
              previousClaim == nil || previousClaim == owner.uuidString else {
            // Preserve ambiguous legacy data for recovery, out of all live stores.
            if let raw = shared.object(forKey: SharedKeys.allSchedulesKey) {
                guard writeVerified(raw, to: local, key: legacyScheduleBackup) else { return false }
            }
            return finishUpgrade(local)
        }
        guard writeVerified(owner.uuidString, to: local, key: migrationClaim) else { return false }
        let workspace = FocusWorkspace(owner: owner)
        for name in setupKeys {
            guard let source = local.object(forKey: name) else { continue }
            let target = workspace.key(name)
            // A retry can already have a valid, newer account-specific value.
            if local.object(forKey: target) == nil,
               !writeVerified(source, to: local, key: target) { return false }
        }
        if let source = shared.object(forKey: SharedKeys.allSchedulesKey)
            ?? local.object(forKey: SharedKeys.legacySchedulesKey) {
            let target = workspace.key(SharedKeys.allSchedulesKey)
            if shared.object(forKey: target) == nil,
               !writeVerified(source, to: shared, key: target) { return false }
        }
        if runtimeOwner == nil,
           !writeVerified(owner.uuidString, to: shared, key: runtimeOwnerKey) { return false }
        return finishUpgrade(local)
    }

    static let legacyScheduleBackup = "jn.focus.unassignedSchedules.v1"

    enum Transition: Equatable { case unchanged, replace, recover }

    /// Run under the same short lock as a monitor start. Stop monitoring only
    /// after releasing that lock, as the scheduling queue can acquire it too.
    static func beginTransition(to owner: UUID?, in shared: UserDefaults) -> Transition {
        let current = shared.string(forKey: runtimeOwnerKey)
        if let owner, owner.uuidString == current { return .unchanged }
        if shared.bool(forKey: SharedKeys.isAppsBlockedKey) { return .recover }
        if current == nil, owner == nil, shared.bool(forKey: SharedKeys.accountDeletionQuiescenceKey) {
            return .unchanged
        }
        shared.set(true, forKey: SharedKeys.accountDeletionQuiescenceKey)
        return .replace
    }

    static func finishTransition(to owner: UUID?, in shared: UserDefaults) {
        for key in SharedKeys.accountOwnedTransientKeys {
            shared.removeObject(forKey: key)
        }
        shared.set(owner?.uuidString, forKey: runtimeOwnerKey)
        shared.synchronize()
    }
}
