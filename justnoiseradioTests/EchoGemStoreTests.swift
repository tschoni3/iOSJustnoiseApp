import Foundation
import XCTest
@testable import justnoiseradio

final class EchoGemStoreTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("EchoGemTests-\(UUID().uuidString)", isDirectory: true)
    private let accountID = UUID()
    private var store: EchoGemStore {
        EchoGemStore(accountID: accountID, applicationSupportDirectory: root)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    private func gem() -> EchoGem {
        EchoGem(
            id: UUID(),
            card: EchoCard(
                index: 0, language: "en", title: "The Crossroads",
                insight: "Two paths can protect different needs.",
                question: "Which part of your current job would you miss?"
            ),
            savedAt: Date(timeIntervalSinceReferenceDate: 700_000_000.25)
        )
    }

    func testReopenAndRemoveUndoKeepExactCardSnapshotAndNoSourceFields() throws {
        let kept = gem()
        XCTAssertEqual(try store.load(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        try store.save([kept])
        XCTAssertEqual(try store.load(), [kept])
        try store.save([])
        XCTAssertFalse(try store.hasSavedGems())
        try store.save([kept])
        XCTAssertEqual(try store.load(), [kept])

        let data = try Data(contentsOf: store.fileURL)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(payload.keys), ["schemaVersion", "accountID", "gems"])
        XCTAssertEqual(payload["schemaVersion"] as? Int, 1)
        let rows = try XCTUnwrap(payload["gems"] as? [[String: Any]])
        let row = try XCTUnwrap(rows.first)
        XCTAssertEqual(Set(row.keys), ["id", "card", "savedAt"])
        let card = try XCTUnwrap(row["card"] as? [String: Any])
        XCTAssertEqual(Set(card.keys), ["index", "language", "title", "insight", "question"])

        let folder = store.fileURL.deletingLastPathComponent()
        let values = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
        #if !targetEnvironment(simulator)
        let attributes = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)
        XCTAssertEqual(attributes[.protectionKey] as? FileProtectionType, .complete)
        #endif
    }

    func testTextOnlyCollectionUpgradesAndInvalidArtworkCannotOverwriteIt() throws {
        let legacy = gem()
        try store.save([legacy])
        var card = legacy.card
        card.sketch = EchoSketch(strokes: [
            .init(ink: .green, points: [.zero, CGPoint(x: 0.39, y: 0.25)]),
            .init(ink: .orange, points: [CGPoint(x: 1, y: 1)])
        ])
        let illustrated = EchoGem(id: UUID(), card: card, savedAt: .now)
        try store.save([illustrated, legacy])
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: store.fileURL)) as? [String: Any])
        XCTAssertEqual(payload["schemaVersion"] as? Int, 2)
        XCTAssertEqual(try store.load(), [illustrated, legacy])
        for points: [CGPoint] in [[], [CGPoint(x: -1, y: 2)]] {
            card.sketch = EchoSketch(strokes: [.init(ink: .green, points: points)])
            XCTAssertThrowsError(try store.save([EchoGem(id: UUID(), card: card, savedAt: .now)]))
            XCTAssertEqual(try store.load(), [illustrated, legacy])
        }
        try store.save([legacy])
        XCTAssertNil(try store.load().first?.card.sketch)
        try store.removeAll()
        XCTAssertFalse(try store.hasSavedGems())
    }

    func testSwitchingAccountsNeverSharesOrRemovesTheOtherCollection() throws {
        let other = EchoGemStore(accountID: UUID(), applicationSupportDirectory: root)
        let first = gem()
        let second = gem()
        try store.save([first])
        XCTAssertEqual(try other.load(), [])
        try other.save([second])
        XCTAssertEqual(try store.load(), [first])
        try store.removeAll()
        try store.removeAll()
        XCTAssertEqual(try store.load(), [])
        XCTAssertEqual(try other.load(), [second])
    }

    func testStorageFailureDoesNotCommitAndRetrySucceeds() throws {
        let kept = gem()
        let folder = store.fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data().write(to: folder)
        XCTAssertThrowsError(try store.save([kept]))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
        try FileManager.default.removeItem(at: folder)
        try store.save([kept])
        XCTAssertThrowsError(try store.save([kept, kept]))
        XCTAssertEqual(try store.load(), [kept])
    }

    func testUnexpectedOwnerAndCorruptDataAreNeverExposedOrOverwritten() throws {
        let other = EchoGemStore(accountID: UUID(), applicationSupportDirectory: root)
        try other.save([gem()])
        for bytes in [try Data(contentsOf: other.fileURL), Data("invalid".utf8)] {
            try bytes.write(to: store.fileURL)
            XCTAssertThrowsError(try store.load())
            XCTAssertThrowsError(try store.save([gem()]))
            XCTAssertThrowsError(try store.save([]))
            XCTAssertEqual(try Data(contentsOf: store.fileURL), bytes)
            try store.removeAll()
        }
    }

    func testRedirectToAnotherOwnersFileIsRejected() throws {
        let other = EchoGemStore(accountID: UUID(), applicationSupportDirectory: root)
        let kept = gem()
        try other.save([kept])
        try FileManager.default.createSymbolicLink(at: store.fileURL, withDestinationURL: other.fileURL)
        XCTAssertThrowsError(try store.load())
        XCTAssertThrowsError(try store.save([gem()]))
        XCTAssertThrowsError(try store.removeAll())
        XCTAssertEqual(try other.load(), [kept])
    }
}
