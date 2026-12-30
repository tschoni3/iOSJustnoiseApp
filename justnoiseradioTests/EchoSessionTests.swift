#if ECHO_ENABLED
import SwiftUI
import XCTest
@testable import justnoiseradio

final class EchoSessionTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("echo-\(UUID())")
    private let identity = EchoIdentity(accountID: UUID(), start: Date().addingTimeInterval(-125))

    private var store: EchoGemStore {
        EchoGemStore(accountID: identity.accountID, applicationSupportDirectory: root)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    @MainActor private func open() -> EchoSession {
        let session = EchoSession(identity: identity, store: store, isCurrent: { true })
        session.reducedMotion = true
        session.present()
        return session
    }

    @MainActor private func deal(_ session: EchoSession) throws -> EchoPerspective {
        session.send(starter: "I am torn between keeping my job and starting a studio.")
        session.send(starter: "I want to protect my income.")
        XCTAssertEqual(session.actions, ["card", "continue", "decline"])
        session.choose("card")
        let deck = try XCTUnwrap(session.perspectives.values.first)
        XCTAssertNil(deck.card)
        XCTAssertFalse(try store.hasSavedGems())
        session.turn(deck)
        XCTAssertEqual(deck.card?.title, "The Crossroads")
        return deck
    }

    @MainActor func testFromZapToCrossroadsToNextZap() throws {
        let session = open()
        session.draft = "unsent draft sentinel"
        let deck = try deal(session)
        let card = try XCTUnwrap(deck.card)
        XCTAssertTrue(session.keep(card))
        XCTAssertFalse(session.keep(card))
        session.turn(deck)
        XCTAssertEqual(deck.card?.title, "The Compass")
        session.showGems(true)
        XCTAssertEqual(session.gems.map(\.card), [card])
        session.showGems(false)
        session.backToZap()
        XCTAssertFalse(session.presented)
        session.present()
        XCTAssertEqual(session.draft, "unsent draft sentinel")
        XCTAssertEqual(session.messages.count, 5)
        session.end()
        session.end()
        XCTAssertTrue(session.draft.isEmpty)
        XCTAssertTrue(session.messages.isEmpty)
        XCTAssertTrue(session.perspectives.isEmpty)
        XCTAssertTrue(session.gems.isEmpty)
        let next = EchoSession(identity: EchoIdentity(accountID: identity.accountID, start: Date()),
                               store: store, isCurrent: { true })
        next.present()
        XCTAssertTrue(next.messages.isEmpty)
        XCTAssertEqual(next.gems.map(\.card), [card])
        let content = try String(contentsOf: store.fileURL, encoding: .utf8)
        XCTAssertFalse(content.contains("sentinel"))
        XCTAssertFalse(content.contains("I want to protect my income."))
        XCTAssertFalse(content.contains("The Compass"))
    }

    @MainActor func testRemoveUndoAndSettingsPurge() throws {
        let session = open()
        let card = try XCTUnwrap(try deal(session).card)
        XCTAssertTrue(session.keep(card))
        let gem = try XCTUnwrap(session.gems.first)
        session.remove(gem)
        XCTAssertFalse(session.saved(card))
        session.undo()
        XCTAssertEqual(try store.load(), [gem])
        session.remove(gem)
        session.collectionCleared(for: UUID())
        XCTAssertNotNil(session.removed)
        session.collectionCleared(for: identity.accountID)
        session.undo()
        XCTAssertFalse(try store.hasSavedGems())
    }

    @MainActor func testWriteFailureThenRetryAndUnreadableCollection() throws {
        let session = open()
        let card = try XCTUnwrap(try deal(session).card)
        try Data([1]).write(to: root)
        XCTAssertFalse(session.keep(card))
        XCTAssertTrue(session.writeFailed)
        XCTAssertFalse(session.saved(card))
        try FileManager.default.removeItem(at: root)
        XCTAssertTrue(session.keep(card))
        XCTAssertFalse(session.writeFailed)
        XCTAssertEqual(try store.load().count, 1)
        try Data([2]).write(to: store.fileURL)
        session.reload()
        XCTAssertTrue(session.readFailed)
        session.remove(try XCTUnwrap(session.gems.first))
        XCTAssertEqual(try Data(contentsOf: store.fileURL), Data([2]))
    }

    @MainActor func testGuardBeforeKeepAndAfterSessionReplacement() throws {
        var current = true
        let session = EchoSession(identity: identity, store: store, isCurrent: { current })
        session.reducedMotion = true
        session.present()
        let card = try XCTUnwrap(try deal(session).card)
        current = false
        XCTAssertFalse(session.keep(card))
        XCTAssertTrue(session.ended)
        XCTAssertFalse(try store.hasSavedGems())
        let host = EchoHost()
        host.open(identity, isCurrent: { false })
        XCTAssertNil(host.session)
        host.open(identity, isCurrent: { true })
        let first = try XCTUnwrap(host.session)
        first.draft = "private"
        first.backToZap()
        host.reconcile(identity)
        host.open(identity, isCurrent: { true })
        XCTAssertTrue(host.session === first)
        XCTAssertEqual(first.draft, "private")
        host.reconcile(EchoIdentity(accountID: identity.accountID, start: identity.start.addingTimeInterval(30)))
        XCTAssertTrue(first.ended)
        XCTAssertTrue(first.draft.isEmpty)
        host.open(identity, isCurrent: { true })
        let second = try XCTUnwrap(host.session)
        host.reconcile(EchoIdentity(accountID: UUID(), start: identity.start))
        XCTAssertTrue(second.ended)
        XCTAssertNil(host.session)
    }

    @MainActor func testEarlyStopKeepsDraftUntilTheHostConfirmsEnd() async throws {
        let name = "EchoStop-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let model = NFCViewModel()
        defer { model.quiesceForAccountDeletion() }
        defaults.set(true, forKey: SharedKeys.isAppsBlockedKey)
        defaults.set(Date(), forKey: SharedKeys.sessionStartKey)
        model.restoreBlockingState(from: defaults)
        let owner = identity.accountID
        let key = try XCTUnwrap(model.echoIdentity(accountID: owner, defaults: defaults))
        let host = EchoHost()
        host.open(key) { model.echoIdentity(accountID: owner, defaults: defaults) == key }
        let current = try XCTUnwrap(host.session)
        current.draft = "still here"
        current.backToZap()
        model.startScanning(purpose: .sessionToggle)
        await Task.yield()
        XCTAssertFalse(model.scanningZap)
        XCTAssertTrue(model.isAppsBlocked)
        host.reconcile(model.echoIdentity(accountID: owner, defaults: defaults))
        XCTAssertTrue(host.session === current)
        XCTAssertEqual(current.draft, "still here")
        defaults.set(false, forKey: SharedKeys.isAppsBlockedKey)
        host.reconcile(model.echoIdentity(accountID: owner, defaults: defaults))
        XCTAssertNil(host.session)
        XCTAssertTrue(current.draft.isEmpty)
    }

    @MainActor func testRealZapIdentityRequiresAgreementAndLiveClockAdvances() async throws {
        let name = "EchoTests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let model = NFCViewModel()
        let id = identity.accountID
        defaults.set(true, forKey: SharedKeys.isAppsBlockedKey)
        defaults.set(identity.start, forKey: SharedKeys.sessionStartKey)
        model.restoreBlockingState(from: defaults)
        defer { model.quiesceForAccountDeletion() }
        XCTAssertEqual(model.echoIdentity(accountID: id, defaults: defaults), identity)
        XCTAssertNil(model.echoIdentity(accountID: nil, defaults: defaults))
        let host = EchoHost()
        let initial = model.elapsedTime
        host.open(identity) { [identity] in model.echoIdentity(accountID: id, defaults: defaults) == identity }
        let active = try XCTUnwrap(host.session)
        active.send(starter: "I want to start a studio.")
        XCTAssertTrue(active.thinking)
        host.reconcile(model.echoIdentity(accountID: id, defaults: defaults))
        XCTAssertTrue(host.session === active)
        defaults.set(identity.start.addingTimeInterval(30), forKey: SharedKeys.sessionStartKey)
        host.reconcile(model.echoIdentity(accountID: id, defaults: defaults))
        XCTAssertTrue(active.ended)
        try await Task.sleep(for: .milliseconds(1300))
        XCTAssertTrue(active.messages.isEmpty)
        XCTAssertGreaterThan(model.elapsedTime, initial)
        XCTAssertTrue(model.isAppsBlocked)
        defaults.set(identity.start, forKey: SharedKeys.sessionStartKey)
        defaults.set(true, forKey: SharedKeys.accountDeletionQuiescenceKey)
        XCTAssertNil(model.echoIdentity(accountID: id, defaults: defaults))
        defaults.set(false, forKey: SharedKeys.accountDeletionQuiescenceKey)
        defaults.set(false, forKey: SharedKeys.isAppsBlockedKey)
        XCTAssertNil(model.echoIdentity(accountID: id, defaults: defaults))
    }

    @MainActor func testQuietSketchDraftAndSafetyOverride() throws {
        let session = open()
        session.draft = String(repeating: "A", count: 3_201)
        session.send()
        XCTAssertTrue(session.tooLong)
        XCTAssertTrue(session.messages.isEmpty)
        session.choose("listen")
        session.send(starter: "I feel overwhelmed.")
        session.sendSketch()
        XCTAssertEqual(session.messages.count, 2)
        session.sketch = EchoSketch(strokes: [.init(ink: .green, points: [CGPoint(x: 0.1, y: 0.3)])])
        session.sendSketch()
        XCTAssertTrue(session.sketch.isEmpty)
        XCTAssertEqual(session.messages.count, 3)
        session.choose("reflect")
        XCTAssertFalse(session.listening)
        XCTAssertEqual(session.messages.count, 4)
        session.choose("card")
        let old = try XCTUnwrap(session.perspectives.values.first)
        session.send(starter: "I am not safe.")
        XCTAssertTrue(session.support)
        XCTAssertFalse(session.hasCover)
        session.turn(old)
        session.choose("card")
        XCTAssertTrue(session.perspectives.isEmpty)
        XCTAssertNil(old.card)
        XCTAssertFalse(try store.hasSavedGems())
    }

    @MainActor func testDoubleTapAndDelayedResponse() async throws {
        let session = open()
        session.reducedMotion = false
        session.send(starter: "I feel overwhelmed.")
        session.send(starter: "duplicate")
        XCTAssertEqual(session.messages.count, 1)
        try await Task.sleep(for: .milliseconds(1250))
        XCTAssertEqual(session.messages.count, 2)
        session.choose("card")
        let deck = try XCTUnwrap(session.perspectives.values.first)
        session.turn(deck)
        let first = try XCTUnwrap(deck.card)
        session.turn(deck)
        XCTAssertEqual(deck.card, first)
        try await Task.sleep(for: .milliseconds(750))
        session.turn(deck)
        XCTAssertNotEqual(deck.card, first)
        session.end()
    }
}
#endif
