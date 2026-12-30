import XCTest
@testable import justnoiseradio

final class ScheduleStoreRecoveryTests: XCTestCase {
    private let sharedKey = SharedKeys.allSchedulesKey
    private let legacyKey = SharedKeys.legacySchedulesKey
    private let example = Schedule(name: "Read", modeId: UUID(),
                                   date: Date(timeIntervalSinceReferenceDate: 12345),
                                   repeatWeekdays: [2, 4])

    private func isolatedDefaults() throws -> UserDefaults {
        let suite = "ScheduleRecovery.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return defaults
    }

    func testOneBrokenRecordPreservesTheWholePayloadAndIgnoresStaleLegacyData() throws {
        let shared = try isolatedDefaults()
        let legacy = try isolatedDefaults()
        let store = ScheduleStore(sharedDefaults: shared, legacyDefaults: legacy)
        let record = try JSONEncoder().encode(example)
        let damaged = Data("[".utf8) + record + Data(",{}]".utf8)
        let stale = Data("[]".utf8)
        shared.set(damaged, forKey: sharedKey)
        legacy.set(stale, forKey: legacyKey)

        XCTAssertNil(store.load())
        XCTAssertFalse(store.save([]))
        XCTAssertFalse(store.save([example]))
        XCTAssertEqual(shared.data(forKey: sharedKey), damaged)
        XCTAssertEqual(legacy.data(forKey: legacyKey), stale)
    }

    func testWrongTypeAndUnreadableLegacyAreNotMissingData() throws {
        let shared = try isolatedDefaults()
        let legacy = try isolatedDefaults()
        let store = ScheduleStore(sharedDefaults: shared, legacyDefaults: legacy)
        shared.set("unreadable", forKey: sharedKey)
        XCTAssertNil(store.load())
        XCTAssertFalse(store.save([example]))
        XCTAssertEqual(shared.string(forKey: sharedKey), "unreadable")

        shared.removeObject(forKey: sharedKey)
        let truncated = Data("[".utf8)
        legacy.set(truncated, forKey: legacyKey)
        XCTAssertNil(store.load())
        XCTAssertFalse(store.save([]))
        XCTAssertNil(shared.object(forKey: sharedKey))
        XCTAssertEqual(legacy.data(forKey: legacyKey), truncated)
    }

    func testFreshStoreAndIntentionalClearWorkButStaleWritesFail() throws {
        let shared = try isolatedDefaults()
        let store = ScheduleStore(sharedDefaults: shared, legacyDefaults: try isolatedDefaults())
        XCTAssertEqual(store.load(), [])
        XCTAssertNil(shared.object(forKey: sharedKey))
        XCTAssertTrue(store.save([example], replacing: []))
        XCTAssertFalse(store.save([], replacing: []))
        XCTAssertEqual(store.load(), [example])
        XCTAssertTrue(store.save([], replacing: [example]))
        XCTAssertEqual(store.load(), [])
    }

    @MainActor
    func testLoadAndMutationsProtectDamagedDataUntilRetry() throws {
        let shared = try isolatedDefaults()
        let store = ScheduleStore(sharedDefaults: shared, legacyDefaults: try isolatedDefaults())
        let model = NFCViewModel(
            installationStateProvider: .init(isActivated: { true }, emergencyUnzapCount: { 3 }),
            liveActivityClient: .live, scheduleStore: store
        )
        model.isAppsBlocked = true // Keep the live Device Activity monitor out of this test.
        let damaged = Data("[{}]".utf8)
        shared.set(damaged, forKey: sharedKey)
        model.loadSchedules()
        XCTAssertTrue(model.scheduleStorageUnavailable)
        model.addSchedule(example)
        XCTAssertTrue(model.schedules.isEmpty)
        XCTAssertEqual(shared.data(forKey: sharedKey), damaged)

        // Whitespace makes an unintended decode/encode cycle observable.
        let valid = Data("  ".utf8) + (try JSONEncoder().encode([example]))
        shared.set(valid, forKey: sharedKey)
        model.loadSchedules()
        XCTAssertFalse(model.scheduleStorageUnavailable)
        XCTAssertEqual(shared.data(forKey: sharedKey), valid)

        shared.set(damaged, forKey: sharedKey)
        shared.set(example.id.uuidString, forKey: SharedKeys.lastFiredScheduleIdKey)
        shared.set(300, forKey: SharedKeys.lastFiredEpochKey)
        model.consumeScheduleFireMarkers(in: shared)
        model.schedules[0].isEnabled = false
        model.deleteSchedules(byIDs: [example.id])
        XCTAssertTrue(model.scheduleStorageUnavailable)
        XCTAssertEqual(model.schedules, [example])
        XCTAssertEqual(shared.data(forKey: sharedKey), damaged)
        XCTAssertEqual(shared.string(forKey: SharedKeys.lastFiredScheduleIdKey), example.id.uuidString)
        XCTAssertEqual(shared.integer(forKey: SharedKeys.lastFiredEpochKey), 300)

        shared.set(valid, forKey: sharedKey)
        model.loadSchedules()
        model.consumeScheduleFireMarkers(in: shared)
        XCTAssertEqual(store.load()?.first?.lastFireDate, Date(timeIntervalSince1970: 300))
        XCTAssertNil(shared.object(forKey: SharedKeys.lastFiredScheduleIdKey))
    }
}
