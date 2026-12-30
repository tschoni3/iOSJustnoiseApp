import Foundation

/// The single persistence boundary for schedules created by the main app.
///
/// Schedules live in the app group because the Device Activity extension also
/// needs them. The legacy standard-defaults store is read once and migrated so
/// existing App Store users keep their schedules after upgrading.
struct ScheduleStore {
    private let sharedDefaults: UserDefaults
    private let legacyDefaults: UserDefaults

    init(
        sharedDefaults: UserDefaults = JNShared.suite,
        legacyDefaults: UserDefaults = .standard
    ) {
        self.sharedDefaults = sharedDefaults
        self.legacyDefaults = legacyDefaults
    }

    /// An absent store is empty. A present but unreadable store must survive for recovery.
    func load() -> [Schedule]? {
        if let value = sharedDefaults.object(forKey: SharedKeys.allSchedulesKey) {
            guard let data = value as? Data else { return nil }
            return try? JSONDecoder().decode([Schedule].self, from: data)
        }

        guard let legacy = legacyDefaults.object(forKey: SharedKeys.legacySchedulesKey) else { return [] }
        guard let data = legacy as? Data,
              let schedules = try? JSONDecoder().decode([Schedule].self, from: data),
              write(data) else { return nil }
        legacyDefaults.removeObject(forKey: SharedKeys.legacySchedulesKey)
        return schedules
    }

    /// Recheck the source on every write, including automatic updates after a scheduled start.
    @discardableResult
    func save(_ schedules: [Schedule], replacing expected: [Schedule]? = nil) -> Bool {
        guard let current = load(), expected == nil || current == expected,
              let data = try? JSONEncoder().encode(schedules) else { return false }
        return write(data)
    }

    private func write(_ data: Data) -> Bool {
        sharedDefaults.set(data, forKey: SharedKeys.allSchedulesKey)
        return sharedDefaults.synchronize() && sharedDefaults.data(forKey: SharedKeys.allSchedulesKey) == data
    }
}
