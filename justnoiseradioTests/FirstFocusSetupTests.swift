import XCTest
@testable import justnoiseradio

final class FirstFocusSetupTests: XCTestCase {
    func testFreshFocusIsOnlyADraftUntilSaveWithTargets() throws {
        var setup = try XCTUnwrap(FirstFocusSetup(modes: [], selected: nil))
        let original = setup.draft
        XCTAssertEqual(original.name, "Focus")
        XCTAssertTrue(setup.isNew)
        XCTAssertFalse(setup.accept(original, in: []))
        XCTAssertEqual(setup.draft.id, original.id)
        XCTAssertTrue(setup.isNew)
        XCTAssertTrue(setup.needsChoice)
        XCTAssertEqual(setup.targetCount(selected: nil), 0)
    }

    func testEarlierCustomModeKeepsItsOwnHomeWhenSetupResumes() {
        let custom = Mode(name: "Morning")
        XCTAssertNil(FirstFocusSetup(modes: [custom], selected: custom))
    }

    func testReviewKeepsSavedFocusSeparateAndReusesItsOwnMode() throws {
        let custom = Mode(name: "Morning")
        let focus = Mode(name: "Focus")
        let original = [custom, focus]
        var setup = try XCTUnwrap(FirstFocusSetup(modes: original, selected: custom, review: true))
        XCTAssertTrue(setup.isReview)
        XCTAssertTrue(setup.needsChoice)
        XCTAssertTrue(setup.isNew)
        XCTAssertNotEqual(setup.draft.id, focus.id)
        XCTAssertEqual(setup.draft.name, "Focus 2")
        XCTAssertFalse(setup.accept(custom, in: original))
        XCTAssertEqual(setup.targetCount(selected: custom), 0)
        let retry = try XCTUnwrap(FirstFocusSetup(modes: original + [setup.draft], selected: focus, review: true))
        XCTAssertFalse(retry.isNew)
        XCTAssertEqual(retry.draft.id, setup.draft.id)
        XCTAssertFalse(retry.draft.selectedApps.hasBlockingTargets)
        XCTAssertEqual(retry.draft.name, "Focus 2")
    }

    func testReviewCanUseFocusWithoutBeingMistakenForRealSetup() throws {
        let preview = try XCTUnwrap(FirstFocusSetup(modes: [], selected: nil, review: true)).draft
        XCTAssertEqual(preview.name, "Focus")
        for selected in [preview, nil] {
            let real = try XCTUnwrap(FirstFocusSetup(modes: [preview], selected: selected))
            XCTAssertTrue(real.isNew)
            XCTAssertNotEqual(real.draft.id, preview.id)
            XCTAssertEqual(real.draft.name, "Focus 2")
        }
    }

    func testOnlyGeneratedReplayNamesAreUpgradedOnce() throws {
        let preview = try XCTUnwrap(FirstFocusSetup(modes: [], selected: nil, review: true)).draft
        for oldName in ["Focus (test)", "Focus (test 2)", "Focus (test 10)"] {
            let userMode = Mode(name: oldName)
            XCTAssertNil(FirstFocusSetup.legacyReviewRename(in: [userMode]))
            let old = Mode(id: preview.id, name: oldName)
            XCTAssertEqual(FirstFocusSetup.legacyReviewRename(in: [old])?.name, "Focus")
            var modes = [userMode, old, Mode(name: " Focus "), Mode(name: "FOCUS 2")]
            let rename = try XCTUnwrap(FirstFocusSetup.legacyReviewRename(in: modes))
            XCTAssertEqual(rename.index, 1)
            XCTAssertEqual(rename.name, "Focus 3")
            modes[rename.index].name = rename.name
            XCTAssertNil(FirstFocusSetup.legacyReviewRename(in: modes))
            let retry = try XCTUnwrap(FirstFocusSetup(modes: modes, selected: userMode, review: true))
            XCTAssertEqual(retry.draft.id, preview.id)
            XCTAssertEqual(retry.draft.name, "Focus 3")
        }
    }

    func testCustomReviewNameSurvivesUpgradeAndReplay() throws {
        var preview = try XCTUnwrap(FirstFocusSetup(modes: [], selected: nil, review: true)).draft
        for name in ["Morning", "Focus (test 1)", "Focus (test) after work"] {
            preview.name = name
            XCTAssertNil(FirstFocusSetup.legacyReviewRename(in: [preview]))
            let retry = try XCTUnwrap(FirstFocusSetup(modes: [preview], selected: nil, review: true))
            XCTAssertEqual(retry.draft.name, name)
        }
    }

    #if targetEnvironment(simulator)
    private final class ReplayModel: NFCViewModel {
        override func loadSchedules() {}
        override func endLiveActivity(completedSession: Session? = nil) {}
    }

    @MainActor
    func testUpgradeWaitsForIdleLaunchAndKeepsTheSelectedReplay() throws {
        let defaults = UserDefaults.standard
        let shared = JNShared.suite
        let keys = ["modes", "selectedModeID", "selectedModeName"]
        let saved = keys.map { defaults.object(forKey: $0) }
        let preferred = shared.object(forKey: SharedKeys.preferredModeIdKey)
        let blocked = shared.object(forKey: SharedKeys.isAppsBlockedKey)
        defer {
            for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) }
            shared.set(preferred, forKey: SharedKeys.preferredModeIdKey)
            shared.set(blocked, forKey: SharedKeys.isAppsBlockedKey)
        }

        let focus = Mode(name: "Focus")
        var old = try XCTUnwrap(FirstFocusSetup(modes: [focus], selected: focus, review: true)).draft
        old.name = "Focus (test)"
        let original = try JSONEncoder().encode([focus, old])
        defaults.set(original, forKey: "modes")
        defaults.set(old.id.uuidString, forKey: "selectedModeID")
        defaults.set(old.name, forKey: "selectedModeName")
        shared.removeObject(forKey: SharedKeys.preferredModeIdKey)
        shared.set(true, forKey: SharedKeys.isAppsBlockedKey)
        let running = ReplayModel()
        running.hydrateOnLaunch()
        XCTAssertEqual(running.selectedMode?.name, old.name)
        XCTAssertEqual(defaults.data(forKey: "modes"), original)

        shared.set(false, forKey: SharedKeys.isAppsBlockedKey)
        let idle = ReplayModel()
        idle.hydrateOnLaunch()
        XCTAssertEqual(idle.selectedMode?.id, old.id)
        XCTAssertEqual(idle.selectedMode?.name, "Focus 2")
        XCTAssertEqual(defaults.string(forKey: "selectedModeName"), "Focus 2")
        XCTAssertNil(shared.string(forKey: SharedKeys.preferredModeIdKey))
        let stored = try JSONDecoder().decode([Mode].self, from: XCTUnwrap(defaults.data(forKey: "modes")))
        XCTAssertEqual(stored.map(\.id), [focus.id, old.id])
        XCTAssertEqual(stored.map(\.name), ["Focus", "Focus 2"])
    }
    #endif

    func testRepeatedAttemptsPreserveFocusIdentity() throws {
        let focus = Mode(name: "Focus")
        let setup = try XCTUnwrap(FirstFocusSetup(modes: [focus], selected: focus))
        XCTAssertEqual(setup.draft.id, focus.id)
        XCTAssertFalse(setup.isNew)
        XCTAssertTrue(setup.needsChoice)
        XCTAssertEqual(setup.targetCount(selected: focus), 0)
    }
}
