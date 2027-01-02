import XCTest
@testable import justnoiseradio

final class FocusWorkspaceTests: XCTestCase {
    private func isolatedDefaults() throws -> UserDefaults {
        let suite = "jn.focus.tests." + UUID().uuidString
        let result = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { result.removePersistentDomain(forName: suite) }
        return result
    }

    private final class Model: NFCViewModel {
        @MainActor override func endLiveActivity(completedSession: Session? = nil) {}
    }

    private final class RecoveryModel: NFCViewModel {
        @MainActor var requestedUnlock = false
        // Stop at the Screen Time boundary. Keep the simulator app group untouched.
        @MainActor override func unblockApplications() { requestedUnlock = true }
    }

    @MainActor
    func testOwnerlessSessionCanReachEmergencyUnlockWithNoCredits() throws {
        let local = try isolatedDefaults(), shared = try isolatedDefaults()
        let model = RecoveryModel(
            installationStateProvider: .init(isActivated: { true }, emergencyUnzapCount: { 0 }),
            liveActivityClient: .live,
            scheduleStore: ScheduleStore(sharedDefaults: shared, legacyDefaults: local)
        )
        shared.set(true, forKey: SharedKeys.isAppsBlockedKey)
        shared.set(Date().addingTimeInterval(-600), forKey: SharedKeys.sessionStartKey)
        XCTAssertEqual(FocusWorkspace.beginTransition(to: UUID(), in: shared), .recover)
        model.selectHistoryOwner(nil)
        model.restoreBlockingState(from: shared)
        XCTAssertTrue(model.isAppsBlocked)
        XCTAssertNil(model.selectedMode)
        var challenge = model.beginEmergencyChallenge()
        model.useEmergencyUnzap(challenge: challenge)
        XCTAssertFalse(model.requestedUnlock)
        for _ in 0..<3 {
            let answer = challenge.question.split(separator: " ").compactMap { Int($0) }.reduce(0, +)
            XCTAssertTrue(challenge.submit(String(answer)))
        }
        model.useEmergencyUnzap(challenge: challenge)
        XCTAssertTrue(model.requestedUnlock)
        XCTAssertTrue(model.lastStopWasEmergency)
        XCTAssertNil(model.historyOwner)
        XCTAssertTrue(model.sessionHistory.isEmpty)
    }

    @MainActor
    func testModeSelectionAndSchedulesSurviveOnlyForTheirOwner() throws {
        let local = try isolatedDefaults(), shared = try isolatedDefaults()
        let a = UUID(), b = UUID()
        let marker = Mode(name: "First account"), other = Mode(name: "Other account")
        let plan = Schedule(name: "Private", modeId: marker.id, date: Date(), isEnabled: false)
        func model() -> Model {
            let model = Model(
                installationStateProvider: .init(isActivated: { true }, emergencyUnzapCount: { 3 }),
                liveActivityClient: .live,
                scheduleStore: ScheduleStore(sharedDefaults: shared, legacyDefaults: local)
            )
            model.isHydrated = true
            return model
        }
        let first = model()
        first.selectHistoryOwner(a)
        first.modes = [Mode(name: "Work"), marker]
        first.selectedMode = marker
        first.isAppsBlocked = true // Prevent actual DeviceActivity arming while saving a fixture.
        first.addSchedule(plan)
        first.isAppsBlocked = false
        XCTAssertEqual(first.schedules, [plan])
        first.pendingDisableScheduleId = plan.id
        first.selectHistoryOwner(nil)
        first.loadSchedules()
        XCTAssertTrue(first.modes.isEmpty)
        XCTAssertNil(first.selectedMode)
        XCTAssertNil(first.pendingDisableScheduleId)
        XCTAssertTrue(first.schedules.isEmpty)
        first.selectHistoryOwner(b)
        XCTAssertEqual(first.historyOwner, b)
        XCTAssertTrue(first.sessionHistory.isEmpty)
        XCTAssertTrue(first.modes.isEmpty)
        XCTAssertNil(first.selectedMode)
        XCTAssertTrue(first.schedules.isEmpty)
        first.modes = [other]
        first.selectedMode = other
        first.selectHistoryOwner(a)
        XCTAssertEqual(first.modes.map(\.name), ["Work", marker.name])
        XCTAssertEqual(first.selectedMode?.id, marker.id)
        XCTAssertEqual(first.schedules, [plan])
        let relaunched = model()
        relaunched.selectHistoryOwner(b)
        XCTAssertEqual(relaunched.modes.map(\.id), [other.id])
        XCTAssertEqual(relaunched.selectedMode?.id, other.id)
        XCTAssertTrue(relaunched.schedules.isEmpty)
        XCTAssertNil(local.object(forKey: "modes"))
        XCTAssertNil(shared.object(forKey: SharedKeys.allSchedulesKey))
    }

    func testContinuingLoginCanUpgradeOnceButNewLoginCannotClaimOlderData() throws {
        let local = try isolatedDefaults(), shared = try isolatedDefaults()
        let a = FocusWorkspace(owner: UUID()), b = FocusWorkspace(owner: UUID())
        let marker = Mode(name: "Old account")
        let modes = try JSONEncoder().encode([marker])
        let schedule = Schedule(name: "Private", modeId: marker.id, date: Date(), isEnabled: false)
        let plans = try JSONEncoder().encode([schedule])
        local.set(modes, forKey: "modes")
        local.set(marker.id.uuidString, forKey: "selectedModeID")
        local.set(true, forKey: JNOnboarding.pendingKey)
        local.set(marker.id.uuidString, forKey: FirstZapSession.modeKey)
        shared.set(plans, forKey: SharedKeys.allSchedulesKey)
        XCTAssertTrue(FocusWorkspace.prepareUpgrade(launchOwner: a.owner, signedIn: a.owner, local: local, shared: shared))
        XCTAssertEqual(local.data(forKey: a.key("modes")), modes)
        XCTAssertEqual(local.string(forKey: a.key("selectedModeID")), marker.id.uuidString)
        XCTAssertEqual(FirstZapSession(defaults: local, workspace: a).pendingModeID, marker.id)
        XCTAssertNil(FirstZapSession(defaults: local, workspace: b).pendingModeID)
        XCTAssertEqual(shared.data(forKey: a.key(SharedKeys.allSchedulesKey)), plans)
        XCTAssertEqual(FocusWorkspace.beginTransition(to: a.owner, in: shared), .unchanged)
        local.removeObject(forKey: a.key("modes"))
        XCTAssertTrue(FocusWorkspace.prepareUpgrade(launchOwner: b.owner, signedIn: b.owner, local: local, shared: shared))
        XCTAssertNil(local.object(forKey: a.key("modes")))
        XCTAssertNil(local.object(forKey: b.key("modes")))
        XCTAssertNil(shared.object(forKey: b.key(SharedKeys.allSchedulesKey)))
    }

    func testAmbiguousUpgradeNeverAssignsUnownedModesOrSchedulesToNextLogin() throws {
        for signedOut in [true, false] {
            let local = try isolatedDefaults(), shared = try isolatedDefaults()
            let person = FocusWorkspace(owner: UUID())
            let data = Data("damaged legacy schedule".utf8)
            local.set(Data("[]".utf8), forKey: "modes")
            shared.set(data, forKey: SharedKeys.allSchedulesKey)
            XCTAssertTrue(FocusWorkspace.prepareUpgrade(launchOwner: UUID(), signedIn: signedOut ? nil : person.owner,
                                                        local: local, shared: shared))
            FocusWorkspace.finishTransition(to: nil, in: shared)
            XCTAssertTrue(FocusWorkspace.prepareUpgrade(launchOwner: person.owner, signedIn: person.owner,
                                                        local: local, shared: shared))
            XCTAssertEqual(local.data(forKey: FocusWorkspace.legacyScheduleBackup), data)
            XCTAssertNil(local.object(forKey: person.key("modes")))
            XCTAssertNil(shared.object(forKey: person.key(SharedKeys.allSchedulesKey)))
        }
    }

    func testAnActiveSessionMustBeRecoveredBeforeItsOwnerCanChange() throws {
        let shared = try isolatedDefaults()
        let a = UUID(), b = UUID()
        shared.set(a.uuidString, forKey: FocusWorkspace.runtimeOwnerKey)
        shared.set(true, forKey: SharedKeys.isAppsBlockedKey)
        shared.set(true, forKey: SharedKeys.activationKey)
        shared.set("A", forKey: SharedKeys.activeModeIdKey)
        shared.set(9988, forKey: SharedKeys.plannedStartKey)
        XCTAssertEqual(FocusWorkspace.beginTransition(to: nil, in: shared), .recover)
        XCTAssertEqual(FocusWorkspace.beginTransition(to: b, in: shared), .recover)
        XCTAssertTrue(shared.bool(forKey: SharedKeys.isAppsBlockedKey))
        XCTAssertFalse(shared.bool(forKey: SharedKeys.accountDeletionQuiescenceKey))
        XCTAssertEqual(FocusWorkspace.beginTransition(to: a, in: shared), .unchanged)
        shared.set(false, forKey: SharedKeys.isAppsBlockedKey)
        XCTAssertEqual(FocusWorkspace.beginTransition(to: b, in: shared), .replace)
        XCTAssertFalse(FocusSessionTransition.canStart(in: shared))
        FocusWorkspace.finishTransition(to: b, in: shared)
        XCTAssertTrue(shared.bool(forKey: SharedKeys.activationKey))
        XCTAssertNil(shared.object(forKey: SharedKeys.activeModeIdKey))
        XCTAssertNil(shared.object(forKey: SharedKeys.plannedStartKey))
        XCTAssertEqual(shared.string(forKey: FocusWorkspace.runtimeOwnerKey), b.uuidString)
    }

    func testMultiAccountUpgradeDoesNotGiveTheLastLoginTheWholeDevicesSetup() throws {
        let local = try isolatedDefaults(), shared = try isolatedDefaults()
        let owner = FocusWorkspace(owner: UUID())
        local.set(Data("[]".utf8), forKey: "sessionHistory.v2." + UUID().uuidString)
        local.set(Data("[]".utf8), forKey: "modes")
        XCTAssertTrue(FocusWorkspace.prepareUpgrade(launchOwner: owner.owner, signedIn: owner.owner,
                                                    local: local, shared: shared))
        XCTAssertNil(local.object(forKey: owner.key("modes")))
        XCTAssertNotNil(local.object(forKey: "modes"))
        XCTAssertNil(shared.object(forKey: FocusWorkspace.runtimeOwnerKey))
    }

    func testOnlyInterruptedMigrationMayResumeForSameAccount() throws {
        let local = try isolatedDefaults(), owner = UUID()
        func candidate(_ cached: UUID?, _ scheduler: String? = nil) -> UUID? {
            FocusWorkspace.continuingOwner(cached: cached, scheduler: scheduler, local: local)
        }
        XCTAssertNil(candidate(owner))
        XCTAssertNil(candidate(owner, owner.uuidString))
        local.set(Data("[]".utf8), forKey: "sessionHistory.v2." + owner.uuidString)
        XCTAssertNil(candidate(owner, owner.uuidString))
        local.set(owner.uuidString, forKey: "jn.focus.legacyClaim.v1")
        XCTAssertNil(candidate(nil))
        XCTAssertNil(candidate(UUID()))
        XCTAssertNil(candidate(owner, UUID().uuidString))
        XCTAssertEqual(candidate(owner), owner)
        XCTAssertEqual(candidate(owner, owner.uuidString), owner)
    }

    func testUnowned112SetupRemainsPrivateAcrossRecoveryAndRelaunch() throws {
        for active in [false, true] {
            let local = try isolatedDefaults(), shared = try isolatedDefaults()
            let person = FocusWorkspace(owner: UUID())
            let marker = Mode(name: "Other user's mode")
            let modes = try JSONEncoder().encode([marker])
            let plan = Schedule(name: "Private", modeId: marker.id, date: Date(), isEnabled: true)
            let plans = try JSONEncoder().encode([plan])
            local.set(modes, forKey: "modes")
            local.set(marker.name, forKey: "selectedModeName")
            shared.set(plans, forKey: SharedKeys.allSchedulesKey)
            shared.set(42, forKey: SharedKeys.plannedStartKey)
            shared.set(active, forKey: SharedKeys.isAppsBlockedKey)
            shared.set(true, forKey: SharedKeys.activationKey)
            shared.set(2, forKey: SharedKeys.emergencyUnzapKey)
            let launch = FocusWorkspace.continuingOwner(cached: person.owner, scheduler: nil, local: local)
            XCTAssertNil(launch)
            XCTAssertTrue(FocusWorkspace.prepareUpgrade(launchOwner: launch, signedIn: person.owner,
                                                        local: local, shared: shared))
            if active {
                XCTAssertEqual(FocusWorkspace.beginTransition(to: person.owner, in: shared), .recover)
                XCTAssertTrue(shared.bool(forKey: SharedKeys.isAppsBlockedKey))
                XCTAssertNil(shared.string(forKey: FocusWorkspace.runtimeOwnerKey))
                shared.set(false, forKey: SharedKeys.isAppsBlockedKey)
            }
            XCTAssertEqual(FocusWorkspace.beginTransition(to: person.owner, in: shared), .replace)
            FocusWorkspace.finishTransition(to: person.owner, in: shared)
            XCTAssertTrue(FocusWorkspace.prepareUpgrade(launchOwner: person.owner, signedIn: person.owner,
                                                        local: local, shared: shared))
            XCTAssertNil(local.object(forKey: person.key("modes")))
            XCTAssertNil(local.object(forKey: person.key("selectedModeName")))
            XCTAssertNil(shared.object(forKey: person.key(SharedKeys.allSchedulesKey)))
            XCTAssertNil(shared.object(forKey: SharedKeys.plannedStartKey))
            XCTAssertEqual(local.data(forKey: "modes"), modes)
            XCTAssertEqual(local.data(forKey: FocusWorkspace.legacyScheduleBackup), plans)
            XCTAssertTrue(shared.bool(forKey: SharedKeys.activationKey))
            XCTAssertEqual(shared.integer(forKey: SharedKeys.emergencyUnzapKey), 2)
        }
    }

    func testDeletingOneAccountCannotRemoveAnotherAccountsSavedSetup() throws {
        let local = try isolatedDefaults(), shared = try isolatedDefaults()
        let a = FocusWorkspace(owner: UUID()), b = FocusWorkspace(owner: UUID())
        for person in [a, b] {
            local.set("private", forKey: person.key("selectedModeName"))
            shared.set(Data("[]".utf8), forKey: person.key(SharedKeys.allSchedulesKey))
            local.set(true, forKey: person.key(JNOnboarding.pendingKey))
        }
        a.remove(from: local, shared: shared)
        XCTAssertNil(local.object(forKey: a.key("selectedModeName")))
        XCTAssertNil(local.object(forKey: a.key(JNOnboarding.pendingKey)))
        XCTAssertNil(shared.object(forKey: a.key(SharedKeys.allSchedulesKey)))
        XCTAssertEqual(local.string(forKey: b.key("selectedModeName")), "private")
        XCTAssertTrue(local.bool(forKey: b.key(JNOnboarding.pendingKey)))
        XCTAssertNotNil(shared.object(forKey: b.key(SharedKeys.allSchedulesKey)))
    }
}
