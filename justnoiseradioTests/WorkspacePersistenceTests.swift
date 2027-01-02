import XCTest
@testable import justnoiseradio

/// Real preferences can be readable even when the optional flush reports false.
final class WorkspacePersistenceTests: XCTestCase {
    private final class Defaults: UserDefaults {
        var droppedKey: String?
        override func synchronize() -> Bool { false }
        override func set(_ value: Any?, forKey key: String) {
            guard key != droppedKey else { return }
            super.set(value, forKey: key)
        }
    }

    private func isolated() throws -> Defaults {
        let suite = "jn.persistence." + UUID().uuidString
        let defaults = try XCTUnwrap(Defaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return defaults
    }

    func testInterrupted109WithTwoModesAndNoScheduleCanFinishOnRetry() throws {
        let local = try isolated(), shared = try isolated()
        let id = UUID(), workspace = FocusWorkspace(owner: id)
        let modes = try JSONEncoder().encode([Mode(name: "Work"), Mode(name: "Rest")])
        local.set(modes, forKey: "modes")
        local.set(modes, forKey: workspace.key("modes"))
        local.set(id.uuidString, forKey: "jn.focus.legacyClaim.v1")
        shared.set(id.uuidString, forKey: FocusWorkspace.runtimeOwnerKey)
        XCTAssertTrue(FocusWorkspace.prepareUpgrade(launchOwner: id, signedIn: id, local: local, shared: shared))
        XCTAssertTrue(local.bool(forKey: FocusWorkspace.migrationKey))
        XCTAssertNil(local.object(forKey: "jn.focus.legacyClaim.v1"))
        XCTAssertEqual(local.data(forKey: workspace.key("modes")), modes)
        XCTAssertEqual(FocusWorkspace.beginTransition(to: id, in: shared), .unchanged)
    }

    func testFailedFlushWithReadableScheduleDoesNotDisableScheduling() throws {
        let local = try isolated(), shared = try isolated()
        let id = UUID(), workspace = FocusWorkspace(owner: id)
        let plan = Schedule(name: "Test", modeId: UUID(), date: Date(), isEnabled: false)
        let data = try JSONEncoder().encode([plan])
        shared.set(data, forKey: SharedKeys.allSchedulesKey)
        XCTAssertTrue(FocusWorkspace.prepareUpgrade(launchOwner: id, signedIn: id, local: local, shared: shared))
        let key = workspace.key(SharedKeys.allSchedulesKey)
        let store = ScheduleStore(sharedDefaults: shared, legacyDefaults: local, storageKey: key)
        XCTAssertEqual(store.load(), [plan])
        XCTAssertTrue(store.save([], replacing: [plan]))
        shared.droppedKey = key
        XCTAssertFalse(store.save([plan], replacing: []))
        XCTAssertEqual(store.load(), [])
    }

    func testRealWriteFailurePreservesOriginalAndAllowsRetry() throws {
        let local = try isolated(), shared = try isolated()
        let id = UUID(), workspace = FocusWorkspace(owner: id)
        let modes = try JSONEncoder().encode([Mode(name: "Focus")])
        local.set(modes, forKey: "modes")
        local.droppedKey = workspace.key("modes")
        XCTAssertFalse(FocusWorkspace.prepareUpgrade(launchOwner: id, signedIn: id, local: local, shared: shared))
        XCTAssertNil(local.object(forKey: FocusWorkspace.migrationKey))
        XCTAssertEqual(local.data(forKey: "modes"), modes)
        local.droppedKey = nil
        XCTAssertTrue(FocusWorkspace.prepareUpgrade(launchOwner: id, signedIn: id, local: local, shared: shared))
        XCTAssertEqual(local.data(forKey: workspace.key("modes")), modes)
    }

    func testSignedOutBackupMustBeReadableBeforeOwnerChange() throws {
        let local = try isolated(), shared = try isolated()
        let data = Data("original".utf8)
        shared.set(data, forKey: SharedKeys.allSchedulesKey)
        local.droppedKey = FocusWorkspace.legacyScheduleBackup
        XCTAssertFalse(FocusWorkspace.prepareUpgrade(launchOwner: nil, signedIn: nil, local: local, shared: shared))
        XCTAssertNil(local.object(forKey: FocusWorkspace.migrationKey))
        XCTAssertEqual(shared.data(forKey: SharedKeys.allSchedulesKey), data)
        local.droppedKey = nil
        XCTAssertTrue(FocusWorkspace.prepareUpgrade(launchOwner: nil, signedIn: nil, local: local, shared: shared))
        XCTAssertEqual(local.data(forKey: FocusWorkspace.legacyScheduleBackup), data)
    }
}
