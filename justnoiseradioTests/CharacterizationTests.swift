import Combine
import UIKit
import XCTest
@testable import justnoiseradio

final class FocusAppConfigurationTests: XCTestCase {
    @MainActor
    func testLaunchUsesTheAppWordmarkAtTheCenterOfEveryScreenSize() throws {
        let name = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "UILaunchStoryboardName") as? String)
        _ = try XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "storyboardc"))
        let storyboard = UIStoryboard(name: name, bundle: .main)
        let controller = try XCTUnwrap(storyboard.instantiateInitialViewController())
        let view = try XCTUnwrap(controller.view)
        let logo = try XCTUnwrap(view.subviews.compactMap { $0 as? UIImageView }.first)
        let expected = try XCTUnwrap(UIImage(named: JustNoiseWordmark.launchAsset))
        // Storyboard decoding and asset lookup may create distinct UIImage
        // instances. Compare the artwork at the same size and scale.
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 126, height: 25))
        func artwork(_ image: UIImage) -> Data {
            renderer.pngData { _ in
                image.draw(in: CGRect(x: 0, y: 0, width: 126, height: 25))
            }
        }
        let actual = try XCTUnwrap(logo.image)
        XCTAssertEqual(artwork(actual), artwork(expected))
        XCTAssertNotEqual(actual.renderingMode, .alwaysTemplate)
        XCTAssertEqual(logo.contentMode, .scaleAspectFit)
        for size in [CGSize(width: 375, height: 667), CGSize(width: 393, height: 852),
                     CGSize(width: 440, height: 956)] {
            view.frame = CGRect(origin: .zero, size: size)
            view.layoutIfNeeded()
            XCTAssertEqual(logo.center.x, view.bounds.midX, accuracy: 0.5)
            XCTAssertEqual(logo.center.y, view.bounds.midY, accuracy: 0.5)
            XCTAssertEqual(logo.bounds.height, 25, accuracy: 0.5)
            XCTAssertEqual(logo.bounds.width, 25 * expected.size.width / expected.size.height, accuracy: 0.5)
        }
        let screenshot = UIGraphicsImageRenderer(bounds: view.bounds).image { context in
            view.layer.render(in: context.cgContext)
        }
        let attachment = XCTAttachment(image: screenshot, quality: .original)
        attachment.name = "launch-wordmark"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testLiveTimerAndOptInDictationConfiguration() throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)
        XCTAssertEqual(info["NSSupportsLiveActivities"] as? Bool, true)
        #if ECHO_ENABLED
        XCTAssertFalse((info["NSMicrophoneUsageDescription"] as? String ?? "").isEmpty)
        XCTAssertFalse((info["NSSpeechRecognitionUsageDescription"] as? String ?? "").isEmpty)
        #else
        XCTAssertNil(info["NSMicrophoneUsageDescription"])
        XCTAssertNil(info["NSSpeechRecognitionUsageDescription"])
        #endif
        let backgroundModes = info["UIBackgroundModes"] as? [String] ?? []
        XCTAssertFalse(backgroundModes.contains("remote-notification"))
    }

    @MainActor
    func testRestoredZapKeepsTickingFromItsSavedStart() async throws {
        let suite = "RestoredZap.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let start = Date().addingTimeInterval(-125)
        defaults.set(true, forKey: SharedKeys.isAppsBlockedKey)
        defaults.set(start, forKey: SharedKeys.sessionStartKey)

        let model = NFCViewModel()
        model.restoreBlockingState(from: defaults)
        XCTAssertTrue(model.isAppsBlocked)
        let restored = model.elapsedTime
        XCTAssertEqual(restored, Date().timeIntervalSince(start), accuracy: 1)

        let tick = expectation(description: "The restored timer advances")
        let observer = model.$elapsedTime.dropFirst().first().sink { elapsed in
            XCTAssertGreaterThan(elapsed, restored)
            XCTAssertEqual(elapsed, Date().timeIntervalSince(start), accuracy: 1)
            tick.fulfill()
        }
        defer { observer.cancel() }
        await fulfillment(of: [tick], timeout: 8)
        model.quiesceForAccountDeletion()
        XCTAssertFalse(model.isAppsBlocked)
        XCTAssertEqual(model.elapsedTime, 0)
    }
}

final class ScheduleStoreCharacterizationTests: XCTestCase {
    private var sharedDefaults: UserDefaults!
    private var legacyDefaults: UserDefaults!
    private var sharedSuiteName: String!
    private var legacySuiteName: String!

    override func setUp() {
        super.setUp()
        sharedSuiteName = "ScheduleStoreTests.shared.\(UUID().uuidString)"
        legacySuiteName = "ScheduleStoreTests.legacy.\(UUID().uuidString)"
        sharedDefaults = UserDefaults(suiteName: sharedSuiteName)
        legacyDefaults = UserDefaults(suiteName: legacySuiteName)
        sharedDefaults.removePersistentDomain(forName: sharedSuiteName)
        legacyDefaults.removePersistentDomain(forName: legacySuiteName)
    }

    override func tearDown() {
        sharedDefaults.removePersistentDomain(forName: sharedSuiteName)
        legacyDefaults.removePersistentDomain(forName: legacySuiteName)
        sharedDefaults = nil
        legacyDefaults = nil
        sharedSuiteName = nil
        legacySuiteName = nil
        super.tearDown()
    }

    func testLegacySchedulesMigrateToTheSharedSourceOfTruth() throws {
        let schedule = Schedule(
            id: try XCTUnwrap(UUID(uuidString: "66666666-6666-6666-6666-666666666666")),
            name: "Deep Work",
            modeId: try XCTUnwrap(UUID(uuidString: "77777777-7777-7777-7777-777777777777")),
            date: Date(timeIntervalSinceReferenceDate: 12_345),
            repeatWeekdays: [2, 4, 6]
        )
        legacyDefaults.set(
            try JSONEncoder().encode([schedule]),
            forKey: SharedKeys.legacySchedulesKey
        )

        let store = ScheduleStore(
            sharedDefaults: sharedDefaults,
            legacyDefaults: legacyDefaults
        )
        let loaded = store.load()

        XCTAssertEqual(loaded, [schedule])
        XCTAssertNil(legacyDefaults.data(forKey: SharedKeys.legacySchedulesKey))
        XCTAssertNotNil(sharedDefaults.data(forKey: SharedKeys.allSchedulesKey))
        XCTAssertEqual(store.load(), [schedule])
    }

    func testSharedSchedulesTakePrecedenceOverStaleLegacyData() throws {
        let sharedSchedule = Schedule(
            id: try XCTUnwrap(UUID(uuidString: "88888888-8888-8888-8888-888888888888")),
            name: "Shared",
            modeId: try XCTUnwrap(UUID(uuidString: "99999999-9999-9999-9999-999999999999")),
            date: Date(timeIntervalSinceReferenceDate: 20_000)
        )
        let staleSchedule = Schedule(
            id: try XCTUnwrap(UUID(uuidString: "AAAAAAAA-1111-1111-1111-111111111111")),
            name: "Legacy",
            modeId: try XCTUnwrap(UUID(uuidString: "BBBBBBBB-1111-1111-1111-111111111111")),
            date: Date(timeIntervalSinceReferenceDate: 10_000)
        )
        let store = ScheduleStore(
            sharedDefaults: sharedDefaults,
            legacyDefaults: legacyDefaults
        )

        store.save([sharedSchedule])
        legacyDefaults.set(
            try JSONEncoder().encode([staleSchedule]),
            forKey: SharedKeys.legacySchedulesKey
        )

        XCTAssertEqual(store.load(), [sharedSchedule])
        XCTAssertNotNil(legacyDefaults.data(forKey: SharedKeys.legacySchedulesKey))
    }
}

final class LegacyModePresetTests: XCTestCase {
    func testOnlyOriginalUnconfiguredPresetsQualifyForRemoval() throws {
        let focusID = try XCTUnwrap(UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB"))
        XCTAssertTrue(Mode(id: focusID, name: "Focus").isUnusedLegacyPreset)
        XCTAssertFalse(Mode(id: focusID, name: "My focus").isUnusedLegacyPreset)
        XCTAssertFalse(Mode(name: "Focus").isUnusedLegacyPreset)
        XCTAssertFalse(Mode(name: "Sleep").isUnusedLegacyPreset)
    }
}

final class ModeDeletionTests: XCTestCase {
    func testLinkedScheduleIncludingDisabledPreventsDeletion() {
        let id = UUID()
        for enabled in [true, false] {
            let schedule = Schedule(name: "Morning", modeId: id, date: Date(), isEnabled: enabled)
            XCTAssertEqual(NFCViewModel.deletionBlock(for: id, activeID: nil, schedules: [schedule]), .scheduled)
            XCTAssertNil(NFCViewModel.deletionBlock(for: UUID(), activeID: nil, schedules: [schedule]))
        }
    }

    func testActiveSessionPreventsDeletion() {
        let id = UUID()
        XCTAssertEqual(NFCViewModel.deletionBlock(for: id, activeID: id, schedules: []), .active)
    }

    @MainActor
    func testDeletionRepairsSelectionAndClearsLastPreference() throws {
        let keys = ["modes", "selectedModeID", "selectedModeName"]
        let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        let preferred = JNShared.suite.object(forKey: SharedKeys.preferredModeIdKey)
        defer {
            for (key, value) in zip(keys, saved) { UserDefaults.standard.set(value, forKey: key) }
            JNShared.suite.set(preferred, forKey: SharedKeys.preferredModeIdKey)
        }
        let vm = NFCViewModel()
        let modes = ["One","Two","Three"].map { Mode(name: $0) }
        vm.modes = modes
        vm.selectedMode = modes[1]
        try vm.deleteMode(id: modes[1].id)
        XCTAssertEqual(vm.selectedMode, modes[2])
        XCTAssertEqual(JNShared.suite.string(forKey: SharedKeys.preferredModeIdKey), modes[2].id.uuidString)
        try vm.deleteMode(id: modes[0].id)
        XCTAssertEqual(vm.selectedMode, modes[2])
        try vm.deleteMode(id: modes[2].id)
        XCTAssertNil(vm.selectedMode)
        XCTAssertNil(UserDefaults.standard.string(forKey: "selectedModeID"))
        XCTAssertNil(UserDefaults.standard.string(forKey: "selectedModeName"))
        XCTAssertNil(JNShared.suite.object(forKey: SharedKeys.preferredModeIdKey))
        vm.addMode(modes[0])
        XCTAssertEqual(vm.selectedMode, modes[0])
    }
}

final class EmergencyChallengeTests: XCTestCase {
    func testThreeCorrectAnswersAndRetries() {
        var attempt = EmergencyChallenge(start: Date())
        var questions = Set<String>()
        for index in 0..<3 {
            XCTAssertFalse(attempt.complete)
            let question = attempt.question
            XCTAssertTrue(questions.insert(question).inserted)
            XCTAssertFalse(attempt.submit("0"))
            XCTAssertEqual(attempt.solved, index)
            XCTAssertEqual(attempt.question, question)
            let sum = question.split(separator: " ").compactMap { Int($0) }.reduce(0, +)
            XCTAssertTrue(attempt.submit(String(sum)))
        }
        XCTAssertTrue(attempt.complete)
        XCTAssertFalse(attempt.submit("1"))
    }
}

final class DrawnDigitsTests: XCTestCase {
    func testSingleDigitsAndChallengeRange() {
        let digits = [
            "304010030718597867827030", "034049", "0220508183470989",
            "00703464868859491908", "400686 6369", "700004448587584909",
            "7020040718497886542406", "009039", "431302305082634316183968887643",
            "838150200104254574828539"
        ]
        func draw(_ n: Int, _ offset: Int) -> [[CGPoint]] {
            digits[n].split(separator: " ").map { part in
                let a = part.compactMap { $0.wholeNumberValue }
                return stride(from: 0, to: a.count, by: 2).map {
                    CGPoint(x: offset + a[$0] * 10, y: a[$0 + 1] * 10)
                }
            }
        }
        for n in 0...31 {
            let strokes = n < 10 ? draw(n, 0) : draw(n / 10, 0) + draw(n % 10, 110)
            XCTAssertEqual(DrawnDigits.read(strokes), String(n))
        }
    }

    func testAngledOneAndTwoStrokeFive() {
        let one = [(275,1894),(293,1848),(341,1765),(408,1650),(457,1580),(480,1565),(480,1620),(457,1790),(452,1850),(453,1945),(473,1964)].map { CGPoint(x:$0.0,y:$0.1) }
        let bar = [(638,1586),(766,1589),(837,1600),(897,1618)].map { CGPoint(x:$0.0,y:$0.1) }
        let curve = [(645,1616),(644,1638),(604,1745),(680,1712),(730,1710),(760,1730),(796,1784),(805,1825),(804,1855),(784,1868),(745,1874),(586,1875),(579,1855),(587,1839)].map { CGPoint(x:$0.0,y:$0.1) }
        XCTAssertEqual(DrawnDigits.read([one, bar, curve]), "15")
        XCTAssertEqual(DrawnDigits.read([Array(one.reversed()), curve, bar]), "15")
        XCTAssertEqual(DrawnDigits.read([one]), "1")
    }

    func testTwelveWithTouchingAndOverlappingDigits() {
        let one = [CGPoint(x: 0, y: 30), CGPoint(x: 40, y: 0), CGPoint(x: 40, y: 90)]
        for offset in [40, 30] {
            let two = [(0, 20), (20, 0), (50, 0), (80, 10), (80, 30), (40, 70), (0, 90), (80, 90)]
                .map { CGPoint(x: $0.0 + offset, y: $0.1) }
            XCTAssertEqual(DrawnDigits.read([one, two]), "12")
            XCTAssertEqual(DrawnDigits.read([two, one]), "12")
        }
    }

    func testBundledModelReadsSevenAndIgnoresStrayTap() {
        let seven = [CGPoint.zero, CGPoint(x: 65, y: 4), CGPoint(x: 55, y: 100)]
        XCTAssertEqual(DrawnDigits.classify([seven]), "7")
        XCTAssertEqual(DrawnDigits.read([[.zero], seven]), "7")
    }

    func testRejectsEmptyTinyAndHorizontalMarks() {
        XCTAssertNil(DrawnDigits.read([]))
        XCTAssertNil(DrawnDigits.read([[.zero, CGPoint(x: 2, y: 1)]]))
        XCTAssertNil(DrawnDigits.read([[.zero, CGPoint(x: 150, y: 4)]]))
    }
}

final class StrictModeTests: XCTestCase {
    @MainActor
    func testLockedSessionRejectsModeChanges() throws {
        let defaults = JNShared.suite
        let key = SharedKeys.strictModeKey
        let previous = defaults.object(forKey: key)
        let preferred = defaults.object(forKey: SharedKeys.preferredModeIdKey)
        let keys = ["modes", "selectedModeID", "selectedModeName"]
        let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer {
            defaults.set(previous, forKey: key)
            defaults.set(preferred, forKey: SharedKeys.preferredModeIdKey)
            for (key, value) in zip(keys, saved) { UserDefaults.standard.set(value, forKey: key) }
        }
        let vm = NFCViewModel()
        let first = Mode(name: "Read")
        let second = Mode(name: "Work")
        vm.modes = [first, second]
        vm.selectedMode = first
        defaults.set(true, forKey: key)
        vm.isAppsBlocked = true
        vm.selectMode(second)
        vm.updateMode(Mode(id: first.id, name: "Changed"))
        vm.addMode(Mode(name: "New"))
        XCTAssertThrowsError(try vm.deleteMode(id: second.id))
        XCTAssertEqual(vm.selectedMode, first)
        XCTAssertEqual(vm.modes, [first, second])
    }

    func testSessionLifecycleAndScheduledStart() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertNil(StrictMode.removalRestriction(in: defaults))
        StrictMode.setEnabled(true, in: defaults, local: true)
        XCTAssertFalse(StrictMode.locked(in: defaults, local: true))
        StrictMode.setEnabled(true, in: defaults, local: false)
        XCTAssertFalse(StrictMode.locked(in: defaults))
        XCTAssertTrue(StrictMode.locked(in: defaults, local: true))
        XCTAssertEqual(StrictMode.removalRestriction(in: defaults), true)
        defaults.set(true, forKey: SharedKeys.isAppsBlockedKey)
        StrictMode.setEnabled(false, in: defaults, local: false)
        XCTAssertTrue(StrictMode.locked(in: defaults))
        defaults.set(false, forKey: SharedKeys.isAppsBlockedKey)
        XCTAssertFalse(StrictMode.locked(in: defaults))
        XCTAssertTrue(defaults.bool(forKey: SharedKeys.strictModeKey))
        StrictMode.setEnabled(false, in: defaults, local: false)
        XCTAssertNil(StrictMode.removalRestriction(in: defaults))
    }
}

final class FocusSessionTransitionTests: XCTestCase {
    func testRearmAndNewStartsRespectBothLocalAndSharedRecoveryState() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertTrue(FocusSessionTransition.canStart(in: defaults))
        XCTAssertFalse(FocusSessionTransition.canStart(in: defaults, local: true))
        defaults.set(true, forKey: SharedKeys.isAppsBlockedKey)
        XCTAssertFalse(FocusSessionTransition.canStart(in: defaults, local: false))
        defaults.set(false, forKey: SharedKeys.isAppsBlockedKey)
        defaults.set(true, forKey: SharedKeys.accountDeletionQuiescenceKey)
        XCTAssertFalse(FocusSessionTransition.canStart(in: defaults))
    }

    func testMonitorRejectsReplacedAlarmOverlapAndReplayAfterUnzap() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date()
        let planned = Int(now.timeIntervalSince1970)
        let id = UUID().uuidString
        func mayDeliver(_ date: Date) -> Bool {
            FocusSessionTransition.canDeliver(in: defaults, planned: planned, scheduleID: id, now: date)
        }
        defaults.set(planned, forKey: SharedKeys.plannedStartKey)
        defaults.set(id, forKey: SharedKeys.activeScheduleIdKey)
        XCTAssertFalse(mayDeliver(now))
        defaults.set("invalid", forKey: SharedKeys.runtimeOwnerKey)
        XCTAssertFalse(mayDeliver(now))
        defaults.set(UUID().uuidString, forKey: SharedKeys.runtimeOwnerKey)
        defaults.set(UUID().uuidString, forKey: SharedKeys.activeScheduleIdKey)
        XCTAssertFalse(mayDeliver(now))
        defaults.set(id, forKey: SharedKeys.activeScheduleIdKey)
        XCTAssertTrue(mayDeliver(now))
        defaults.set(true, forKey: SharedKeys.isAppsBlockedKey)
        XCTAssertFalse(mayDeliver(now))
        defaults.set(false, forKey: SharedKeys.isAppsBlockedKey)
        defaults.set(planned, forKey: SharedKeys.lastApplyEpochKey)
        XCTAssertFalse(mayDeliver(now))
        let nextWeek = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 7, to: now))
        XCTAssertFalse(mayDeliver(nextWeek))
        defaults.set([Calendar.current.component(.weekday, from: now)], forKey: SharedKeys.allowedWeekdaysKey)
        XCTAssertTrue(mayDeliver(nextWeek))
        defaults.set(planned + 600, forKey: SharedKeys.plannedStartKey)
        XCTAssertFalse(mayDeliver(nextWeek))
    }

    @MainActor
    func testRestoreAdoptsScheduledModeEvenWithBadClockAndEditingRefreshesSelection() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let keys = ["modes", "selectedModeID", "selectedModeName"]
        let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        let preferred = JNShared.suite.object(forKey: SharedKeys.preferredModeIdKey)
        let model = NFCViewModel()
        defer {
            model.quiesceForAccountDeletion()
            defaults.removePersistentDomain(forName: suite)
            for (key, value) in zip(keys, saved) { UserDefaults.standard.set(value, forKey: key) }
            JNShared.suite.set(preferred, forKey: SharedKeys.preferredModeIdKey)
        }
        let preferredMode = Mode(name: "Read")
        let scheduled = Mode(name: "Study")
        model.modes = [preferredMode, scheduled]
        model.selectedMode = preferredMode
        let changed = Mode(id: preferredMode.id, name: "Books")
        model.updateMode(changed)
        XCTAssertEqual(model.selectedMode, changed)
        defaults.set(true, forKey: SharedKeys.isAppsBlockedKey)
        defaults.set(scheduled.id.uuidString, forKey: SharedKeys.activeModeIdKey)
        defaults.set(Date().addingTimeInterval(3600), forKey: SharedKeys.sessionStartKey)
        defaults.set("original", forKey: SharedKeys.activeSessionIdKey)
        model.restoreBlockingState(from: defaults)
        XCTAssertTrue(model.isAppsBlocked)
        XCTAssertEqual(model.selectedMode, scheduled)
        XCTAssertEqual(model.elapsedTime, 0)
        XCTAssertFalse(model.hasSessionClock)
        XCTAssertEqual(model.currentSessionId, "original")
        defaults.removeObject(forKey: SharedKeys.activeSessionIdKey)
        defaults.removeObject(forKey: SharedKeys.sessionStartKey)
        model.restoreBlockingState(from: defaults)
        XCTAssertTrue(model.isAppsBlocked)
        XCTAssertFalse(model.hasSessionClock)
        XCTAssertNil(model.currentSessionId)
    }
}
