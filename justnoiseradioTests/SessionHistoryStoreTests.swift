import Foundation
import XCTest
@testable import justnoiseradio

final class SessionHistoryStoreTests: XCTestCase {
    private func isolatedDefaults() throws -> UserDefaults {
        let suite = "SessionHistoryStoreTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return defaults
    }

    func testAppendingPreservesLegacyRowsAndWritesOnlyFocusFields() throws {
        let defaults = try isolatedDefaults()
        let owner = UUID()
        let store = SessionHistoryStore(defaults: defaults, owner: owner)
        let legacyID = UUID()
        let legacy = """
        [{
          "id": "\(legacyID.uuidString)", "startDate": 125.25, "duration": 900.5,
          "transcription": {"transcript":"legacy ] text"},
          "audioFileURL": "file:///example.m4a"
        }]
        """
        defaults.set(Data(legacy.utf8), forKey: "sessionHistory.v2." + owner.uuidString)
        let prior = Session(id: legacyID, startDate: Date(timeIntervalSinceReferenceDate: 125.25), duration: 900.5)
        XCTAssertEqual(try store.load(), [prior])
        let completed = Session(startDate: Date(), duration: 1_200, modeName: "Work")
        try store.append(completed)

        let persisted = try XCTUnwrap(defaults.data(forKey: "sessionHistory.v2." + owner.uuidString))
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: persisted) as? [[String: Any]])
        let original = try XCTUnwrap(rows.first)
        XCTAssertEqual((original["transcription"] as? [String: String])?["transcript"], "legacy ] text")
        XCTAssertEqual(original["audioFileURL"] as? String, "file:///example.m4a")
        let added = try XCTUnwrap(rows.last)
        XCTAssertEqual(Set(added.keys), ["id", "startDate", "duration", "modeName"])
        XCTAssertEqual(try SessionHistoryStore(defaults: defaults, owner: owner).load(), [prior, completed])
    }

    func testHistoryStartsEmptyAndNeverRestoresClearedRecords() throws {
        let defaults = try isolatedDefaults()
        let owner = UUID()
        let store = SessionHistoryStore(defaults: defaults, owner: owner)
        XCTAssertEqual(try store.load(), [])
        let first = Session(startDate: Date(), duration: 60)
        try store.append(first)
        XCTAssertEqual(try store.load(), [first])

        defaults.removeObject(forKey: "sessionHistory.v2." + owner.uuidString)
        let next = Session(startDate: Date(), duration: 90)
        try store.append(next)
        XCTAssertEqual(try store.load(), [next])
    }

    func testUnreadableHistoryIsNeverOverwritten() throws {
        let defaults = try isolatedDefaults()
        let owner = UUID()
        let store = SessionHistoryStore(defaults: defaults, owner: owner)
        let damaged = Data("[{".utf8)
        defaults.set(damaged, forKey: "sessionHistory.v2." + owner.uuidString)
        XCTAssertThrowsError(try store.load())
        XCTAssertThrowsError(try store.append(Session(startDate: Date(), duration: 600)))
        XCTAssertEqual(defaults.data(forKey: "sessionHistory.v2." + owner.uuidString), damaged)
    }
}

extension SessionHistoryStoreTests {
    func testDirectUpgradeNeverAssignsUnownedRowsToEitherLogin() throws {
        let defaults = try isolatedDefaults()
        let legacy = try JSONEncoder().encode([
            Session(startDate: Date(), duration: 101, modeName: "A"),
            Session(startDate: Date(), duration: 102, modeName: "B")
        ])
        defaults.set(legacy, forKey: "sessionHistory")
        for owner in [UUID(), UUID()] {
            let store = SessionHistoryStore(defaults: defaults, owner: owner)
            XCTAssertTrue(try store.load().isEmpty)
            let fresh = Session(startDate: Date(), duration: 60)
            try store.append(fresh)
            XCTAssertEqual(try store.load(), [fresh])
        }
        XCTAssertEqual(defaults.data(forKey: "sessionHistory"), legacy)
    }

    func testBuild49MixedRowsStayIsolatedAcrossSwitchAndRelaunch() throws {
        let defaults = try isolatedDefaults()
        let a = UUID(), b = UUID()
        let key = "sessionHistory." + b.uuidString
        let mixed = try JSONEncoder().encode([
            Session(startDate: Date(), duration: 101, modeName: "A"),
            Session(startDate: Date(), duration: 102, modeName: "B")
        ])
        defaults.set(true, forKey: "jn.history.scoped.v1")
        defaults.set(mixed, forKey: key)
        let alice = SessionHistoryStore(defaults: defaults, owner: a)
        let bob = SessionHistoryStore(defaults: defaults, owner: b)
        XCTAssertTrue(try bob.load().isEmpty)
        XCTAssertTrue(try alice.load().isEmpty)
        let first = Session(startDate: Date(), duration: 90)
        let second = Session(startDate: Date(), duration: 180)
        try alice.append(first)
        try bob.append(second)
        XCTAssertEqual(try SessionHistoryStore(defaults: defaults, owner: b).load(), [second])
        XCTAssertEqual(try SessionHistoryStore(defaults: defaults, owner: a).load(), [first])
        XCTAssertEqual(defaults.data(forKey: key), mixed)
    }

    func testDeletionRemovesBothVersionsOnlyForDeletedOwner() throws {
        let defaults = try isolatedDefaults()
        let a = UUID(), b = UUID()
        let row = Session(startDate: Date(), duration: 120)
        let legacy = Data("corrupt".utf8)
        for owner in [a, b] {
            defaults.set(legacy, forKey: "sessionHistory." + owner.uuidString)
            try SessionHistoryStore(defaults: defaults, owner: owner).append(row)
        }
        let alice = SessionHistoryStore(defaults: defaults, owner: a)
        alice.removeAll()
        alice.removeAll()
        XCTAssertTrue(try alice.load().isEmpty)
        XCTAssertNil(defaults.object(forKey: "sessionHistory." + a.uuidString))
        XCTAssertEqual(defaults.data(forKey: "sessionHistory." + b.uuidString), legacy)
        XCTAssertEqual(try SessionHistoryStore(defaults: defaults, owner: b).load(), [row])
    }

    func testKeyboardChallengeAcceptsOnlyNumericAnswers() throws {
        for input in ["", "-1", "3.2", "1a", "123"] {
            XCTAssertNil(EmergencyChallenge.typedAnswer(input))
        }
        XCTAssertEqual(EmergencyChallenge.typedAnswer(" ٢١ "), "21")
        var challenge = EmergencyChallenge(start: Date())
        for index in 0..<3 {
            XCTAssertFalse(challenge.complete)
            XCTAssertFalse(challenge.submit("0"))
            let result = challenge.question.split(separator: " ").compactMap { Int($0) }.reduce(0,+)
            XCTAssertTrue(challenge.submit(try XCTUnwrap(EmergencyChallenge.typedAnswer(String(result)))))
            XCTAssertEqual(challenge.solved, index + 1)
        }
        XCTAssertTrue(challenge.complete)
    }
}
