import Foundation

/// The single persistence boundary for schedules created by the main app.
///
/// The extension consumes only the armed schedule's runtime keys. Never fall
/// back to a device-wide list for a signed-in workspace.
struct ScheduleStore {
    let sharedDefaults: UserDefaults
    let legacyDefaults: UserDefaults
    private let storageKey: String

    init(
        sharedDefaults: UserDefaults = JNShared.suite,
        legacyDefaults: UserDefaults = .standard,
        storageKey: String = SharedKeys.allSchedulesKey
    ) {
        self.sharedDefaults = sharedDefaults
        self.legacyDefaults = legacyDefaults
        self.storageKey = storageKey
    }

    /// An absent store is empty. A present but unreadable store must survive for recovery.
    func load() -> [Schedule]? {
        if let value = sharedDefaults.object(forKey: storageKey) {
            guard let data = value as? Data else { return nil }
            return try? JSONDecoder().decode([Schedule].self, from: data)
        }

        guard storageKey == SharedKeys.allSchedulesKey,
              let legacy = legacyDefaults.object(forKey: SharedKeys.legacySchedulesKey) else { return [] }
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
        sharedDefaults.set(data, forKey: storageKey)
        return sharedDefaults.data(forKey: storageKey) == data
    }
}
