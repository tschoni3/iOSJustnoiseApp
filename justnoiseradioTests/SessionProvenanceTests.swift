import XCTest
@testable import justnoiseradio

final class SessionProvenanceTests: XCTestCase {
    private final class Model: NFCViewModel {
        @MainActor override func endLiveActivity(completedSession: Session? = nil) {}
    }

    private func isolatedDefaults() throws -> UserDefaults {
        let suite = "SessionProvenanceTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return defaults
    }

    /// Exercise restoration, stop metadata and persistence without touching Screen Time or NFC.
    @MainActor private struct Fixture {
        let shared: UserDefaults
        let local: UserDefaults
        let model: Model
        let owner = UUID()
        let start = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let sessionID = UUID().uuidString
        let mode: Mode

        init(shared: UserDefaults, local: UserDefaults, manual: Bool, mode: Mode) {
            self.shared = shared
            self.local = local
            self.mode = mode
            model = Model(
                installationStateProvider: .init(isActivated: { true }, emergencyUnzapCount: { 3 }),
                liveActivityClient: .live,
                scheduleStore: ScheduleStore(sharedDefaults: shared, legacyDefaults: local)
            )
            model.selectHistoryOwner(owner)
            model.modes = [Mode(name: mode.name), mode]
            shared.set(owner.uuidString, forKey: FocusWorkspace.runtimeOwnerKey)
            shared.set(true, forKey: SharedKeys.isAppsBlockedKey)
            shared.set(start, forKey: SharedKeys.sessionStartKey)
            shared.set(mode.id.uuidString, forKey: SharedKeys.activeModeIdKey)
            shared.set("app", forKey: SharedKeys.shieldOwnerKey)
            if manual { shared.set(sessionID, forKey: SharedKeys.activeSessionIdKey) }
            model.restoreBlockingState(from: shared)
        }

        @discardableResult
        func finish(duration: TimeInterval = 1_200, emergency: Bool = false) -> Session {
            let completed = model.completedSession(in: shared, at: start.addingTimeInterval(duration),
                                                   emergency: emergency)
            shared.set(false, forKey: SharedKeys.isAppsBlockedKey)
            shared.removeObject(forKey: SharedKeys.activeSessionIdKey)
            shared.removeObject(forKey: SharedKeys.sessionStartKey)
            shared.removeObject(forKey: SharedKeys.activeModeIdKey)
            model.stopTimerAndSaveSession(completed)
            model.isAppsBlocked = false
            return completed
        }
    }

    @MainActor private func running(manual: Bool = true, mode: Mode = Mode(name: "Read")) throws -> Fixture {
        try Fixture(shared: isolatedDefaults(), local: isolatedDefaults(), manual: manual, mode: mode)
    }

    func testOlderRowsKeepTheirFieldsWithoutInferringModeFromName() throws {
        let local = try isolatedDefaults(), owner = UUID()
        let key = "sessionHistory.v2." + owner.uuidString
        let prior = """
        [{"id":"\(UUID().uuidString)","startDate":100,"duration":1800,"modeName":"Read","oldField":17}]
        """
        local.set(Data(prior.utf8), forKey: key)
        let store = SessionHistoryStore(defaults: local, owner: owner)
        let new = Session(startDate: Date(), duration: 1_800, modeName: "Read", modeID: UUID(),
                          eligibleForRoutine: true)
        try store.append(new)
        let history = try store.load()
        let old = try XCTUnwrap(history.first)
        XCTAssertEqual(old.modeName, new.modeName)
        XCTAssertNil(old.modeID)
        XCTAssertNil(old.eligibleForRoutine)
        XCTAssertEqual(history.last, new)
        let bytes = try XCTUnwrap(local.data(forKey: key))
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [[String: Any]])
        XCTAssertEqual(rows.first?["oldField"] as? Int, 17)
    }

    @MainActor func testRestoredManualSessionCanHaveAFutureAlarmAndIsOfferedOnlyOnce() throws {
        let f = try running()
        f.shared.set(UUID().uuidString, forKey: SharedKeys.activeScheduleIdKey)
        let completed = f.finish()
        XCTAssertEqual(completed.modeID, f.mode.id)
        XCTAssertEqual(completed.eligibleForRoutine, true)
        XCTAssertEqual(completed.startDate, f.start)
        XCTAssertEqual(completed.duration, 1_200)
        XCTAssertEqual(try SessionHistoryStore(defaults: f.local, owner: f.owner).load(), [completed])
        XCTAssertEqual(f.model.consumeRoutineCandidate(), completed)
        XCTAssertNil(f.model.consumeRoutineCandidate())
    }

    @MainActor func testAdoptedScheduleEmergencyAndSetupNeverCountInLaterHistory() throws {
        let adopted = try running(manual: false)
        let emergency = try running()
        let setup = try running()
        let reviewMode = try XCTUnwrap(FirstFocusSetup(modes: [], selected: nil, review: true)?.draft)
        let review = try running(mode: reviewMode)
        let guide = FirstZapSession(defaults: setup.local, workspace: FocusWorkspace(owner: setup.owner))
        guide.started(id: setup.sessionID)
        for f in [adopted, emergency, setup, review] {
            let completed = f.finish(emergency: f.model === emergency.model)
            XCTAssertEqual(completed.eligibleForRoutine, false)
            XCTAssertNil(f.model.consumeRoutineCandidate())
            XCTAssertEqual(try SessionHistoryStore(defaults: f.local, owner: f.owner).load(), [completed])
        }
        XCTAssertTrue(guide.ended(scannedID: setup.sessionID, review: false))
    }

    @MainActor func testUnreliableSharedStateCannotProduceACandidate() throws {
        let wrongID = try running(), wrongMode = try running(), wrongStart = try running()
        let scheduled = try running(), wrongOwner = try running()
        wrongID.shared.set(UUID().uuidString, forKey: SharedKeys.activeSessionIdKey)
        wrongMode.shared.set(UUID().uuidString, forKey: SharedKeys.activeModeIdKey)
        wrongStart.shared.set(wrongStart.start.addingTimeInterval(60), forKey: SharedKeys.sessionStartKey)
        scheduled.shared.set(Int(scheduled.start.timeIntervalSince1970), forKey: SharedKeys.lastApplyEpochKey)
        wrongOwner.shared.set(UUID().uuidString, forKey: FocusWorkspace.runtimeOwnerKey)
        for f in [wrongID, wrongMode, wrongStart, scheduled, wrongOwner] {
            XCTAssertEqual(f.finish().eligibleForRoutine, false)
            XCTAssertNil(f.model.consumeRoutineCandidate())
        }
        XCTAssertTrue(wrongOwner.model.sessionHistory.isEmpty)
        XCTAssertTrue(try SessionHistoryStore(defaults: wrongOwner.local, owner: wrongOwner.owner).load().isEmpty)
    }

    @MainActor func testSwitchSignOutDeletionAndAnotherStartDiscardPendingOffer() throws {
        let switched = try running()
        let completed = switched.finish()
        switched.model.selectHistoryOwner(UUID())
        XCTAssertTrue(switched.model.sessionHistory.isEmpty)
        XCTAssertNil(switched.model.consumeRoutineCandidate())
        switched.model.selectHistoryOwner(switched.owner)
        XCTAssertEqual(switched.model.sessionHistory, [completed])
        XCTAssertNil(switched.model.consumeRoutineCandidate())

        let signedOut = try running()
        signedOut.finish()
        signedOut.model.selectHistoryOwner(nil)
        XCTAssertNil(signedOut.model.consumeRoutineCandidate())
        let deleted = try running()
        deleted.finish()
        deleted.model.quiesceForAccountDeletion()
        XCTAssertNil(deleted.model.consumeRoutineCandidate())
        let restarted = try running()
        restarted.finish()
        restarted.model.isAppsBlocked = true
        restarted.model.isAppsBlocked = false
        XCTAssertNil(restarted.model.consumeRoutineCandidate())
    }

    @MainActor func testTooShortOrFailedSaveCannotPrompt() throws {
        let short = try running()
        short.finish(duration: 1_199)
        XCTAssertNil(short.model.consumeRoutineCandidate())
        let unreadable = try running()
        let scheduleKey = FocusWorkspace(owner: unreadable.owner).key(SharedKeys.allSchedulesKey)
        unreadable.shared.set(Data("invalid".utf8), forKey: scheduleKey)
        unreadable.model.loadSchedules()
        XCTAssertTrue(unreadable.model.scheduleStorageUnavailable)
        unreadable.finish()
        XCTAssertNil(unreadable.model.consumeRoutineCandidate())

        let failed = try running()
        let key = "sessionHistory.v2." + failed.owner.uuidString
        let original = Data("invalid".utf8)
        failed.local.set(original, forKey: key)
        failed.finish()
        XCTAssertEqual(failed.local.data(forKey: key), original)
        XCTAssertNil(failed.model.consumeRoutineCandidate())
        XCTAssertNil(failed.model.sessionHistory.last?.eligibleForRoutine)
    }

    @MainActor func testDeletingOtherModesSchedulesDoesNotDisarmTheMonitor() throws {
        let shared = try isolatedDefaults()
        let model = Model(
            installationStateProvider: .init(isActivated: { true }, emergencyUnzapCount: { 3 }),
            liveActivityClient: .live,
            scheduleStore: ScheduleStore(sharedDefaults: shared, legacyDefaults: try isolatedDefaults())
        )
        model.isAppsBlocked = true // Keep the real Device Activity rebalance out of this fixture.
        let armed = Schedule(name: "Morning", modeId: UUID(), date: Date())
        let first = Schedule(name: "Read", modeId: UUID(), date: Date())
        let last = Schedule(name: "Read again", modeId: first.modeId, date: Date(), isEnabled: false)
        model.schedules = [first, armed, last]
        shared.set(armed.id.uuidString, forKey: SharedKeys.activeScheduleIdKey)
        shared.set(armed.modeId.uuidString, forKey: SharedKeys.activeModeIdKey)
        shared.set(12345, forKey: SharedKeys.plannedStartKey)

        var stopped: [UUID] = []
        model.deleteSchedules(byIDs: [first.id, last.id]) { stopped.append($0) }
        XCTAssertEqual(model.schedules, [armed])
        XCTAssertTrue(stopped.isEmpty)
        XCTAssertEqual(shared.string(forKey: SharedKeys.activeScheduleIdKey), armed.id.uuidString)
        XCTAssertEqual(shared.string(forKey: SharedKeys.activeModeIdKey), armed.modeId.uuidString)
        XCTAssertEqual(shared.integer(forKey: SharedKeys.plannedStartKey), 12345)

        model.deleteSchedules(byIDs: [armed.id, armed.id]) { id in
            DeviceActivityBridge.stop(scheduleId: id, in: shared) { stopped.append(id) }
        }
        XCTAssertEqual(stopped, [armed.id])
        XCTAssertTrue(model.schedules.isEmpty)
        XCTAssertNil(shared.object(forKey: SharedKeys.activeScheduleIdKey))
        XCTAssertNil(shared.object(forKey: SharedKeys.activeModeIdKey))
    }

    func testStoppingOldAlarmCannotClearAReplacementOrRunningMode() throws {
        let shared = try isolatedDefaults()
        let old = UUID(), replacement = UUID(), mode = UUID()
        shared.set(old.uuidString, forKey: SharedKeys.activeScheduleIdKey)
        shared.set(mode.uuidString, forKey: SharedKeys.activeModeIdKey)
        DeviceActivityBridge.stop(scheduleId: old, in: shared) {
            shared.set(replacement.uuidString, forKey: SharedKeys.activeScheduleIdKey)
            shared.set(67890, forKey: SharedKeys.plannedStartKey)
        }
        DeviceActivityBridge.stop(scheduleId: old, in: shared) { XCTFail("Stale monitor stop") }
        XCTAssertEqual(shared.string(forKey: SharedKeys.activeScheduleIdKey), replacement.uuidString)
        XCTAssertEqual(shared.integer(forKey: SharedKeys.plannedStartKey), 67890)

        shared.set(true, forKey: SharedKeys.isAppsBlockedKey)
        DeviceActivityBridge.stop(scheduleId: replacement, in: shared) {}
        XCTAssertNil(shared.object(forKey: SharedKeys.activeScheduleIdKey))
        XCTAssertNil(shared.object(forKey: SharedKeys.plannedStartKey))
        XCTAssertEqual(shared.string(forKey: SharedKeys.activeModeIdKey), mode.uuidString)
        XCTAssertTrue(shared.bool(forKey: SharedKeys.isAppsBlockedKey))
    }
}
