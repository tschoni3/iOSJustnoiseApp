import Foundation
import XCTest
@testable import justnoiseradio

final class ReviewPromptPolicyTests: XCTestCase {
    private let day: TimeInterval = 24 * 60 * 60
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testRulesMatchPortableFixture() throws {
        let rules = try ReviewPromptFixtureLoader.load().rules
        XCTAssertEqual(ReviewPromptPolicy.minimumSessionDuration, rules.minimumSessionSeconds)
        XCTAssertEqual(ReviewPromptPolicy.requiredQualifyingSessions, rules.requiredQualifyingSessions)
        XCTAssertEqual(ReviewPromptPolicy.minimumInstallAge, rules.minimumInstallDays * day)
        XCTAssertEqual(ReviewPromptPolicy.minimumIntervalBetweenPrompts, rules.minimumDaysBetweenPrompts * day)
    }

    func testQualifyingSessionCases() throws {
        for testCase in try ReviewPromptFixtureLoader.load().qualifyingSessionCases {
            XCTAssertEqual(
                ReviewPromptPolicy.isQualifyingSession(
                    duration: testCase.durationSeconds,
                    interrupted: testCase.interrupted,
                    endedByEmergency: testCase.emergency
                ),
                testCase.expected,
                testCase.id
            )
        }
    }

    func testEligibilityCases() throws {
        for testCase in try ReviewPromptFixtureLoader.load().eligibilityCases {
            let state = ReviewPromptPolicy.State(
                firstLaunchDate: now.addingTimeInterval(-testCase.installAgeDays * day),
                qualifyingSessionCount: testCase.qualifyingSessions,
                lastPromptVersion: testCase.lastPromptVersion,
                lastPromptDate: testCase.daysSinceLastPrompt.map { now.addingTimeInterval(-$0 * day) }
            )
            XCTAssertEqual(
                ReviewPromptPolicy.isEligible(state, currentVersion: testCase.currentVersion, now: now),
                testCase.expected,
                testCase.id
            )
        }
    }

    func testStoreAsksOnThirdQualifyingSessionAfterThreeDaysOnlyOncePerVersion() {
        let (store, defaults) = makeStore(installedDaysAgo: 5)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertFalse(store.recordCompletedSession(duration: 1_800, interrupted: false, endedByEmergency: false, appVersion: "1.1.3", now: now))
        XCTAssertFalse(store.recordCompletedSession(duration: 600, interrupted: false, endedByEmergency: false, appVersion: "1.1.3", now: now))
        XCTAssertFalse(store.recordCompletedSession(duration: 3_600, interrupted: false, endedByEmergency: true, appVersion: "1.1.3", now: now))
        XCTAssertFalse(store.recordCompletedSession(duration: 1_200, interrupted: false, endedByEmergency: false, appVersion: "1.1.3", now: now))
        XCTAssertEqual(store.state(now: now).qualifyingSessionCount, 2)
        XCTAssertTrue(store.recordCompletedSession(duration: 1_200, interrupted: false, endedByEmergency: false, appVersion: "1.1.3", now: now))

        store.recordPrompt(appVersion: "1.1.3", now: now)
        XCTAssertFalse(store.recordCompletedSession(duration: 1_200, interrupted: false, endedByEmergency: false, appVersion: "1.1.3", now: now.addingTimeInterval(400 * day)))
        XCTAssertFalse(store.recordCompletedSession(duration: 1_200, interrupted: false, endedByEmergency: false, appVersion: "1.1.4", now: now.addingTimeInterval(30 * day)))
        XCTAssertTrue(store.recordCompletedSession(duration: 1_200, interrupted: false, endedByEmergency: false, appVersion: "1.1.4", now: now.addingTimeInterval(90 * day)))
    }

    func testFirstLaunchNeverAsksEvenWithManySessions() {
        let (store, defaults) = makeStore(installedDaysAgo: nil)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        for _ in 0..<10 {
            XCTAssertFalse(store.recordCompletedSession(duration: 3_600, interrupted: false, endedByEmergency: false, appVersion: "1.1.3", now: now))
        }
        XCTAssertEqual(store.state(now: now).firstLaunchDate, now)
    }

    func testFirstLaunchDateIsRecordedOnceAndFutureHintsAreIgnored() {
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = ReviewPromptStore(defaults: defaults, installDateHint: { self.now.addingTimeInterval(self.day) })
        XCTAssertEqual(store.registerLaunch(now: now), now)
        XCTAssertEqual(store.registerLaunch(now: now.addingTimeInterval(10 * day)), now)
    }

    func testReviewStateSurvivesAccountDeletionAndHoldsNoIdentifiers() {
        XCTAssertTrue(ReviewPromptStore.Keys.all.isDisjoint(with: LocalAccountDataCleaner.accountOwnedStandardDefaultsKeys))
        for key in ReviewPromptStore.Keys.all {
            XCTAssertFalse(key.localizedCaseInsensitiveContains("uid"), key)
            XCTAssertFalse(key.localizedCaseInsensitiveContains("tag"), key)
            XCTAssertFalse(key.localizedCaseInsensitiveContains("session_id"), key)
        }
    }

    private let suiteName = "ReviewPromptPolicyTests"

    private func makeStore(installedDaysAgo: Double?) -> (ReviewPromptStore, UserDefaults) {
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let hint = installedDaysAgo.map { now.addingTimeInterval(-$0 * day) }
        return (ReviewPromptStore(defaults: defaults, installDateHint: { hint }), defaults)
    }
}

private enum ReviewPromptFixtureLoader {
    static func load() throws -> ReviewPromptFixture {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("product/behavior/review-prompt-policy.v1.json", isDirectory: false)
        let fixture = try JSONDecoder().decode(ReviewPromptFixture.self, from: Data(contentsOf: url))
        XCTAssertEqual(fixture.schemaVersion, 1)
        return fixture
    }
}

private struct ReviewPromptFixture: Decodable {
    struct Rules: Decodable {
        let minimumSessionSeconds: TimeInterval
        let requiredQualifyingSessions: Int
        let minimumInstallDays: Double
        let minimumDaysBetweenPrompts: Double
    }
    struct QualifyingCase: Decodable {
        let id: String
        let durationSeconds: TimeInterval
        let interrupted: Bool
        let emergency: Bool
        let expected: Bool
    }
    struct EligibilityCase: Decodable {
        let id: String
        let installAgeDays: Double
        let qualifyingSessions: Int
        let lastPromptVersion: String?
        let daysSinceLastPrompt: Double?
        let currentVersion: String
        let expected: Bool
    }
    let schemaVersion: Int
    let rules: Rules
    let qualifyingSessionCases: [QualifyingCase]
    let eligibilityCases: [EligibilityCase]
}
