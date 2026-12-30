#if ECHO_ENABLED
import UIKit
import XCTest
@testable import justnoiseradio

final class EchoEventRoundTests: XCTestCase {
    private let owner = UUID()
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("EchoEventTests-\(UUID())", isDirectory: true)
    private var draws: EchoDrawStore { EchoDrawStore(owner: owner, support: root) }
    private var gems: EchoGemStore { EchoGemStore(accountID: owner, applicationSupportDirectory: root) }
    private let sketch = EchoSketch(strokes: [
        .init(ink: .green, points: [.zero, CGPoint(x: 0.5, y: 1)]),
        .init(ink: .blue, points: [CGPoint(x: 1, y: 0.25)])
    ])

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    private func zap(_ number: Int) -> EchoIdentity {
        EchoIdentity(accountID: owner, start: Date(timeIntervalSinceReferenceDate: Double(number) * 60))
    }

    @MainActor private func open(_ number: Int = 1) throws -> EchoEventRound {
        EchoEventRound(identity: zap(number), support: root, saved: try gems.load())
    }

    @MainActor func testDiscoveryOnlyRetiresForOneZapAndOwner() throws {
        let game = try open()
        game.draw()
        XCTAssertTrue(game.retire(saved: false))
        game.draw()
        XCTAssertFalse(EchoReturnGate.isFinished(zap(1), support: root))
        XCTAssertTrue(game.retire(saved: true))
        XCTAssertTrue(EchoReturnGate.isFinished(zap(1), support: root))
        XCTAssertFalse(EchoReturnGate.isFinished(zap(2), support: root))
        XCTAssertFalse(EchoReturnGate.isFinished(.init(accountID: UUID(), start: zap(1).start), support: root))
    }

    @MainActor func testRetiredZapRejectsBothEntryPathsUntilSessionChanges() {
        let host = EchoHost()
        defer { host.reconcile(nil) }
        host.reconcile(zap(1))
        EchoReturnGate.shared.retire(zap(1))
        host.open(zap(1), isCurrent: { true })
        XCTAssertNil(host.session)
        host.open(zap(2), isCurrent: { true })
        XCTAssertEqual(host.session?.identity, zap(2))
        XCTAssertTrue(host.session?.presented == true)
    }

    @MainActor func testRetryAfterGemWriteClearsOnlyTheRetiredCardsReaction() throws {
        let game = try open()
        game.draw()
        let id = try XCTUnwrap(game.progress.openID)
        game.mark = "🧡"
        game.pick = "Garten"
        game.ending = "Der Sommer kommt."
        game.sketch = sketch
        game.ink = sketch
        game.flipped = true
        let gem = EchoGem(id: id, card: try XCTUnwrap(game.snapshot), savedAt: Date())
        game.restore([])
        XCTAssertEqual(game.snapshot, gem.card)
        game.restore([gem])
        game.draw()
        XCTAssertNotNil(game.event)
        XCTAssertNotEqual(game.progress.openID, id)
        XCTAssertFalse(game.edited)
        XCTAssertTrue(game.ending.isEmpty && game.ink.isEmpty)
        XCTAssertFalse(game.flipped)
    }

    @MainActor func testTwentyDistinctEventsAndArtworkMatchTheDeck() {
        let expected = [
            "Night Shift", "Sky Doodle", "First Hello", "Out Loud", "Color Hunt",
            "A Little Air", "Cold Call", "One Line", "Small Thanks", "Sound Check",
            "Shoe Tunes", "The Scenic Route", "Tiny Museum", "Local Lingo", "Open Late",
            "Undercover", "Three Words", "Cloud Walker", "Secret Signal", "Cat for Mayor"
        ]
        let cards = EchoEvent.all
        XCTAssertEqual(cards.count, 20)
        XCTAssertEqual(Set(cards.map(\.title)), Set(expected))
        XCTAssertEqual(Set(cards.map(\.front)).count, 20)
        XCTAssertEqual(Set(cards.map(\.back)).count, 20)
        XCTAssertEqual(cards.filter { $0.type == .play }.count, 4)
        XCTAssertEqual(cards.filter { $0.type == .draw }.count, 3)
        for card in cards {
            XCTAssertEqual(EchoEvent.named(card.title), card)
            XCTAssertNotNil(UIImage(named: card.art.asset), card.title)
            XCTAssertFalse(card.front.isEmpty || card.back.isEmpty)
        }
        for asset in ["EchoFridge", "EchoDisco", "EchoFirefly", "EchoNightCat", "EchoSky",
                      "EchoFaceShine", "EchoFaceTurn", "EchoFaceDoodle", "EchoFacePen"] {
            XCTAssertNotNil(UIImage(named: asset), asset)
        }
    }

    func testShuffleAndSkipAcrossManyZapsIncludingLastToFirstRedraw() throws {
        let titles = Set(EchoEvent.all.map(\.title))
        var deck = EchoDraws(identity: zap(0))
        var session = 0
        var last: String?
        for cycle in 0..<12 {
            var seen = Set<String>()
            for position in 0..<20 {
                // Every twentieth draw is a first pick. Alternate a redraw and
                // a fresh Zap across boundaries, including Zaps with no draw.
                let redraw = position == 0 ? !cycle.isMultiple(of: 2) : position % 3 == 2
                if !redraw {
                    if position == 0 { session += 1; deck.start(zap(session)) }
                    session += 1
                    deck.start(zap(session))
                }
                for _ in 0...(position % 5) { deck.shuffle() }
                XCTAssertEqual(Set(deck.remaining), titles.subtracting(seen))
                XCTAssertNil(deck.event)
                deck.draw()
                let opened = try XCTUnwrap(deck.event)
                XCTAssertNotEqual(opened.title, last)
                XCTAssertTrue(seen.insert(opened.title).inserted)
                XCTAssertEqual(deck.count, redraw ? 2 : 1)
                let id = try XCTUnwrap(deck.openID)
                let remaining = deck.remaining
                // Repeated taps, re-entry and decoding an active draw are idempotent.
                deck = try JSONDecoder().decode(EchoDraws.self, from: JSONEncoder().encode(deck))
                deck.start(zap(session))
                deck.shuffle()
                deck.draw()
                XCTAssertTrue(deck.valid)
                XCTAssertEqual(deck.openID, id)
                XCTAssertEqual(deck.event, opened)
                XCTAssertEqual(deck.remaining, remaining)
                deck.retire()
                XCTAssertEqual(deck.finished, redraw)
                if redraw {
                    deck.draw()
                    XCTAssertNil(deck.openID)
                    XCTAssertEqual(deck.remaining, remaining)
                }
                last = opened.title
            }
            XCTAssertEqual(seen, titles)
        }
    }

    @MainActor func testRelaunchResumesOnlyTheFaceAndNeverRecoversADiscardedCard() throws {
        let first = try open()
        first.shuffle()
        XCTAssertNil(try draws.load())
        first.draw()
        let original = try XCTUnwrap(first.event)
        let id = try XCTUnwrap(first.progress.openID)
        first.pick = "An unsaved contribution"
        first.ending = "An unsaved ending"
        first.mark = "🙃"
        first.sketch = sketch
        first.flipped = true
        let reopened = try open()
        XCTAssertEqual(reopened.event, original)
        XCTAssertEqual(reopened.progress.openID, id)
        XCTAssertFalse(reopened.edited)
        XCTAssertFalse(reopened.flipped)
        XCTAssertTrue(reopened.ending.isEmpty)
        XCTAssertTrue(reopened.retire(saved: false))
        let second = try open()
        XCTAssertNil(second.event)
        second.shuffle()
        second.draw()
        let next = try XCTUnwrap(second.event)
        XCTAssertNotEqual(next.title, original.title)
        XCTAssertNotEqual(second.progress.openID, id)
        XCTAssertFalse(second.retire(saved: false))
        XCTAssertEqual(try open().event, next)
        XCTAssertTrue(second.retire(saved: true))
        let complete = try open()
        complete.shuffle()
        complete.draw()
        XCTAssertTrue(complete.progress.finished)
        XCTAssertNil(complete.event)
        let newZap = try open(2)
        XCTAssertEqual(newZap.progress.count, 0)
        XCTAssertEqual(newZap.progress.remaining.count, 18)
        XCTAssertFalse(newZap.progress.remaining.contains(original.title))
        XCTAssertFalse(newZap.progress.remaining.contains(next.title))
    }

    @MainActor func testSavedGemRetiresAnInterruptedDrawAndDeletingItNeverRestocksTheDeck() throws {
        let round = try open()
        round.draw()
        let id = try XCTUnwrap(round.progress.openID)
        round.pick = "Ein Glühwürmchen"
        round.ending = "Es ruft 800 Cousins an."
        round.sketch = sketch
        round.mark = "🧡"
        round.flipped = true
        let card = try XCTUnwrap(round.snapshot)
        XCTAssertEqual(card.event, round.event)
        XCTAssertEqual(card.reaction, EchoReaction(words: round.pick, ending: round.ending, mark: "🧡", flipped: true))
        let kept = EchoGem(id: id, card: card, savedAt: zap(1).start)
        try gems.save([kept])
        // Simulate process termination after the Gem write and before retire(saved:).
        let recovered = try open()
        XCTAssertNil(recovered.event)
        XCTAssertNil(try draws.load()?.openID)
        XCTAssertEqual(try gems.load(), [kept])
        XCTAssertEqual(try gems.load().first?.card.sketch, sketch)
        let payload = try String(contentsOf: draws.file, encoding: .utf8)
        XCTAssertFalse(payload.contains(round.pick))
        XCTAssertFalse(payload.contains(round.ending))
        try gems.removeAll()
        let next = try open()
        XCTAssertNil(next.event)
        XCTAssertEqual(next.progress.count, 1)
        next.draw()
        XCTAssertNotEqual(next.event?.title, card.title)
        XCTAssertEqual(next.progress.count, 2)
    }

    func testGemSchemasKeepOlderCardsAndRejectReactionsInOldFiles() throws {
        func payload() throws -> [String: Any] {
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: gems.fileURL)) as? [String: Any])
        }
        func gem(_ card: EchoCard) -> EchoGem {
            EchoGem(id: UUID(), card: card, savedAt: zap(3).start)
        }
        var card = EchoCard(index: 1, language: "en", title: "One Line",
                            insight: "Draw the nearest object without lifting your finger.",
                            question: "Give it the eyebrows of a suspicious detective.")
        let old = gem(card)
        try gems.save([old])
        XCTAssertEqual(try payload()["schemaVersion"] as? Int, 1)
        XCTAssertEqual(try gems.load(), [old])
        card.sketch = sketch
        let illustrated = gem(card)
        try gems.save([illustrated, old])
        XCTAssertEqual(try payload()["schemaVersion"] as? Int, 2)
        XCTAssertEqual(try gems.load(), [illustrated, old])
        XCTAssertNil(try gems.load().first?.card.event)
        let event = try XCTUnwrap(EchoEvent.named("One Line"))
        let current = gem(EchoCard(index: event.art.rawValue, language: "en", title: event.title,
                                   insight: event.front, question: event.back, sketch: sketch,
                                   reaction: EchoReaction(words: "My dragon", ending: "", mark: "✨", flipped: false)))
        try gems.save([current, illustrated, old])
        var data = try payload()
        XCTAssertEqual(data["schemaVersion"] as? Int, 3)
        XCTAssertEqual(try gems.load(), [current, illustrated, old])
        data["schemaVersion"] = 2
        let invalid = try JSONSerialization.data(withJSONObject: data)
        try invalid.write(to: gems.fileURL)
        XCTAssertThrowsError(try gems.load())
        XCTAssertThrowsError(try gems.save([old]))
        XCTAssertEqual(try Data(contentsOf: gems.fileURL), invalid)
    }

    @MainActor func testConfirmedLocalCleanupRetiresOnlyTheDeletedOwnersDraws() throws {
        let suite = "EchoDrawCleanup-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let documents = root.appendingPathComponent("Documents", isDirectory: true)
        let temporary = root.appendingPathComponent("tmp", isDirectory: true)
        for directory in [documents, temporary] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let otherID = EchoIdentity(accountID: UUID(), start: zap(1).start)
        let other = EchoDrawStore(owner: otherID.accountID, support: root)
        try other.save(EchoDraws(identity: otherID))
        try open().draw()
        XCTAssertNotNil(try draws.load()?.event)
        let cleaner = LocalAccountDataCleaner(standardDefaults: defaults, sharedDefaults: defaults,
            documentsDirectory: documents, temporaryDirectory: temporary, applicationSupportDirectory: root)
        try cleaner.markCleanupPending(accountID: owner)
        try cleaner.purgePersistedAccountData()
        try cleaner.purgePersistedAccountData()
        XCTAssertNil(try draws.load())
        XCTAssertNotNil(try other.load())
    }

    @MainActor func testInvalidProgressDoesNotResetTheDeckOrExposeAnotherAccount() throws {
        let first = try open()
        first.draw()
        let other = EchoDrawStore(owner: UUID(), support: root)
        XCTAssertNil(try other.load())
        try FileManager.default.copyItem(at: draws.file, to: other.file)
        XCTAssertThrowsError(try other.load())
        try other.removeAll { try FileManager.default.removeItem(at: $0) }
        XCTAssertEqual(try draws.load()?.openID, first.progress.openID)
        let bytes = Data("invalid".utf8)
        try bytes.write(to: draws.file)
        let failed = try open()
        XCTAssertTrue(failed.storageError)
        failed.draw()
        XCTAssertNil(failed.event)
        XCTAssertEqual(try Data(contentsOf: draws.file), bytes)
    }
}
#endif
