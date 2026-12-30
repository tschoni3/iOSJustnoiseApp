#if ECHO_ENABLED
import XCTest
@testable import justnoiseradio

@MainActor
private final class EchoProviderSpy: EchoProviding {
    var replies: [Result<EchoResult, EchoFailure>] = []
    private(set) var requests: [EchoRequest] = []
    private(set) var owners: [UUID] = []
    var pending: CheckedContinuation<EchoResult, Never>?
    var pause = false

    func send(_ request: EchoRequest, accountID: UUID) async throws -> EchoResult {
        requests.append(request)
        owners.append(accountID)
        if pause { return await withCheckedContinuation { pending = $0 } }
        if replies.isEmpty { return .reply(kind: "talk", text: "What do you notice?") }
        return try replies.removeFirst().get()
    }
}

final class EchoAISessionTests: XCTestCase {
    private let owner = UUID()
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("echo-ai-\(UUID())")

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    @MainActor private func open(_ spy: EchoProviderSpy, enabled: Bool = true,
                                 current: @escaping () -> Bool = { true }) -> EchoSession {
        let session = EchoSession(identity: EchoIdentity(accountID: owner, start: Date()),
                                  store: EchoGemStore(accountID: owner, applicationSupportDirectory: root),
                                  provider: spy, replyDirectory: root.appendingPathComponent(UUID().uuidString), isCurrent: current)
        session.reducedMotion = true
        session.present()
        XCTAssertNil(session.dialog)
        XCTAssertTrue(session.needsChoice)
        session.setAI(enabled)
        return session
    }

    @MainActor private func waitFor(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("No state transition", file: file, line: line)
    }

    @MainActor func testServerOffersACoverAndOnlyAnExplicitRevealFetchesTheCard() async throws {
        let spy = EchoProviderSpy()
        spy.replies = [
            .success(.reply(kind: "talk", text: "Was malst du am liebsten?")),
            .success(.reply(kind: "offer", text: "Du vermisst das Mischen deiner Farben.")),
            .success(.card(index: 3, insight: "Die blaue Farbe fehlt dir.", question: "Welches Blau würdest du mischen?"))
        ]
        let session = open(spy)
        defer { session.end() }
        XCTAssertTrue(session.atStart)
        session.draft = "Ich vermisse das Malen im Garten."
        session.submit()
        try await waitFor { !session.busy }
        XCTAssertTrue(spy.requests[0].allowOffer)
        XCTAssertFalse(session.cardOffered)
        session.continueWriting()
        session.draft += "Besonders fehlt mir das Mischen der Farben."
        let text = session.draft
        session.submit()
        try await waitFor { !session.busy }
        XCTAssertTrue(session.cardOffered)
        XCTAssertNil(session.activeCard)
        XCTAssertEqual(spy.requests.map(\.task), ["reply", "reply"])
        session.revealOfferedCard()
        session.revealOfferedCard()
        try await waitFor { !session.busy }
        XCTAssertEqual(spy.requests.map(\.task), ["reply", "reply", "card"])
        XCTAssertEqual(spy.requests.last?.turns.suffix(2).map(\.text),
                       ["Besonders fehlt mir das Mischen der Farben.", "Du vermisst das Mischen deiner Farben."])
        XCTAssertEqual(spy.requests.last?.allowOffer, false)
        XCTAssertEqual(session.activeCard?.card?.question, "Welches Blau würdest du mischen?")
        XCTAssertFalse(session.cardOffered)
        XCTAssertEqual(session.draft, text)
    }

    @MainActor func testGuidedOfferCanBeSkippedAndNeverMovesToAnEditedPage() async throws {
        let spy = EchoProviderSpy()
        let session = open(spy)
        defer { session.end() }
        session.draft = "Ich möchte meinen Job kündigen, aber ich traue mich nicht."
        session.submit()
        try await waitFor { !session.busy }
        XCTAssertTrue(session.cardOffered)
        XCTAssertEqual(session.reflection, "What do you notice?")
        session.passCard()
        XCTAssertFalse(session.cardOffered)
        XCTAssertEqual(session.reflection, "What do you notice?")
        XCTAssertTrue(session.hasAnsweredPage)
        session.submit()
        XCTAssertFalse(session.busy)
        XCTAssertEqual(spy.requests.count, 1)
        session.draft += "\nMir wird klar, dass ich mehr Zeit brauche."
        session.submit()
        try await waitFor { !session.busy }
        XCTAssertEqual(spy.requests.last?.allowOffer, false)
        XCTAssertFalse(session.cardOffered)
        XCTAssertEqual(spy.requests.count, 2)

        let other = open(spy)
        defer { other.end() }
        spy.pause = true
        other.draft = "I miss painting on Sundays."
        other.submit()
        try await waitFor { spy.pending != nil }
        other.draft += " A private addition."
        spy.pending?.resume(returning: .reply(kind: "offer", text: "A question about the weekend."))
        spy.pending = nil
        try await waitFor { !other.busy }
        XCTAssertFalse(other.cardOffered)
        other.revealOfferedCard()
        XCTAssertEqual(spy.requests.count, 3)
        XCTAssertFalse(spy.requests.last?.turns.last?.text.contains("private") ?? true)
    }

    @MainActor func testNoGuidedOfferOnUncertaintySayingNoOrSensitiveText() async throws {
        let spy = EchoProviderSpy()
        let session = open(spy)
        defer { session.end() }
        session.draft = "Ich weiß es nicht."
        session.submit()
        try await waitFor { !session.busy }
        XCTAssertEqual(spy.requests.last?.allowOffer, false)
        XCTAssertFalse(session.cardOffered)
        session.draft = "Ich möchte heute keine Karten."
        session.submit()
        try await waitFor { !session.busy }
        session.draft = "Ich möchte wechseln, aber ich muss noch sparen."
        session.submit()
        try await waitFor { !session.busy }
        XCTAssertFalse(session.cardOffered)
        XCTAssertEqual(spy.requests.last?.allowOffer, false)
        let privateSession = open(spy)
        defer { privateSession.end() }
        let count = spy.requests.count
        privateSession.draft = "I want to change jobs but my email is a@example.com."
        privateSession.submit()
        XCTAssertFalse(privateSession.cardOffered)
        XCTAssertEqual(spy.requests.count, count)
    }

    @MainActor func testRepeatedRepliesStaySeparateAndCannotBeDoubleSubmitted() async throws {
        let spy = EchoProviderSpy()
        let session = open(spy)
        let answer = "Where do you like to paint?"
        defer { session.end() }
        for (index, note) in ["I miss painting.", "My garden"].enumerated() {
            spy.pause = true
            session.draft = note
            session.submit()
            session.submit()
            XCTAssertTrue(session.thinking)
            XCTAssertTrue(session.canCancelReply)
            XCTAssertEqual(session.draft, note)
            XCTAssertEqual(session.messages.count, 2 * index + 1)
            guard case .note(let visible) = session.messages.last?.content else { return XCTFail("Missing thought") }
            XCTAssertEqual(visible, note)
            try await waitFor { spy.pending != nil }
            let pending = try XCTUnwrap(spy.pending)
            spy.pending = nil
            pending.resume(returning: .reply(kind: "talk", text: answer))
            try await waitFor { !session.busy }
            XCTAssertFalse(session.thinking)
            XCTAssertFalse(session.canCancelReply)
            XCTAssertEqual(spy.requests.count, index + 1)
        }
        XCTAssertEqual(Set(session.messages.map(\.id)).count, 4)
        XCTAssertEqual(session.messages.compactMap { message -> String? in
            if case .reply(let words) = message.content { return words }
            return nil
        }, [answer, answer])
    }

    @MainActor func testLocalSubmissionNeverLeavesAnEmptyGapBeforeTheReply() async throws {
        let spy = EchoProviderSpy()
        let session = open(spy, enabled: false)
        session.reducedMotion = false
        defer { session.end() }
        for note in ["I miss painting.", "The garden"] {
            let count = session.messages.count
            session.draft = note
            session.submit()
            XCTAssertEqual(session.messages.count, count + 1)
            XCTAssertFalse(session.canCancelReply)
            for _ in 0..<120 where session.busy {
                guard session.thinking else { return XCTFail("The pending row disappeared before the reply") }
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertFalse(session.busy)
            XCTAssertFalse(session.thinking)
            XCTAssertEqual(session.messages.count, count + 2)
            guard case .reply(let text) = session.messages.last?.content else { return XCTFail("No response") }
            XCTAssertFalse(text.isEmpty)
        }
        XCTAssertTrue(spy.requests.isEmpty)
    }

    @MainActor func testUnavailableAndRefusedRepliesHaveVisibleOutcomesWithoutRetry() async throws {
        let spy = EchoProviderSpy()
        let session = open(spy)
        defer { session.end() }
        spy.replies = [.failure(.timeout), .failure(.refused)]
        session.draft = "I miss painting."
        session.submit()
        try await waitFor { !session.busy }
        XCTAssertEqual(session.notice, .offline)
        XCTAssertEqual(session.messages.count, 2)
        session.draft = "The garden"
        session.submit()
        try await waitFor { !session.busy }
        XCTAssertEqual(session.notice, .refused)
        XCTAssertNil(session.reflection)
        session.submit()
        session.openPageCard()
        XCTAssertNil(session.activeCard)
        XCTAssertEqual(spy.requests.count, 2)
        XCTAssertFalse(session.thinking)
        XCTAssertEqual(session.messages.count, 3)
        guard case .note(let visible) = session.messages.last?.content else { return XCTFail("Missing thought") }
        XCTAssertEqual(visible, "The garden")
    }

    @MainActor func testConsentKeepsContextBoundToOneZapAndNoRetrospectiveUpload() async throws {
        let spy = EchoProviderSpy()
        let session = open(spy, enabled: false)
        session.send(starter: "private before consent")
        XCTAssertTrue(spy.requests.isEmpty)
        session.backToZap()
        session.present()
        XCTAssertFalse(session.needsChoice)
        XCTAssertNil(session.dialog)
        session.setAI(true)
        session.draft = "unsent draft"
        session.send(starter: "A new thought")
        try await waitFor { !session.busy }
        XCTAssertEqual(spy.owners, [owner])
        XCTAssertEqual(spy.requests.first?.turns, [EchoTurn(role: "user", text: "A new thought")])
        XCTAssertEqual(session.draft, "unsent draft")
        session.setAI(false)
        session.send(starter: "Stay here")
        session.setAI(true)
        session.send(starter: "Another thought")
        try await waitFor { !session.busy }
        XCTAssertEqual(spy.requests.count, 2)
        XCTAssertEqual(spy.requests.last?.turns.map(\.text), ["Another thought"])
        session.end()
        XCTAssertFalse(session.aiEnabled)
        XCTAssertNil(session.dialog)
        XCTAssertTrue(session.messages.isEmpty)
    }

    @MainActor func testQuietNotesRequireSecondChoiceAndSketchNeverLeaves() async throws {
        let spy = EchoProviderSpy()
        let session = open(spy)
        session.choose("listen")
        session.send(starter: "I am worried about work")
        session.sketch = EchoSketch(strokes: [.init(ink: .green, points: [.zero])])
        session.sendSketch()
        session.send(starter: "One more thing")
        session.choose("reflect")
        XCTAssertTrue(session.listening)
        XCTAssertEqual(session.dialog, .quietNotes)
        XCTAssertTrue(spy.requests.isEmpty)
        session.reflectQuietNotes(share: true)
        try await waitFor { !session.busy }
        XCTAssertEqual(spy.requests.count, 1)
        XCTAssertEqual(spy.requests.first?.turns.map(\.text), ["I am worried about work", "One more thing"])
        XCTAssertFalse(session.listening)
        session.choose("listen")
        session.send(starter: "Never send this quiet thought")
        session.send(starter: "Reflect")
        XCTAssertEqual(session.dialog, .quietNotes)
        session.reflectQuietNotes(share: false)
        XCTAssertEqual(spy.requests.count, 1)
        session.send(starter: "I like painting")
        try await waitFor { !session.busy }
        XCTAssertEqual(spy.requests.last?.turns.map(\.text), ["I like painting"])
    }

    @MainActor func testListeningDoesNotSendAnEarlierTopicForEmptyOrLocalReflection() async throws {
        let spy = EchoProviderSpy()
        let session = open(spy)
        session.send(starter: "A question about my studio")
        try await waitFor { !session.busy }
        session.choose("listen")
        session.choose("reflect")
        XCTAssertFalse(session.busy)
        XCTAssertEqual(spy.requests.count, 1)
        session.send(starter: "Just listen")
        session.send(starter: "No sharing this")
        session.choose("card")
        session.turn(try XCTUnwrap(session.perspectives.values.first))
        XCTAssertFalse(session.busy)
        XCTAssertEqual(spy.requests.count, 1)
    }

    @MainActor func testNoCloudOnControlSensitiveInputOrLocalSafety() {
        let spy = EchoProviderSpy()
        let session = open(spy)
        session.send(starter: "Hi")
        session.send(starter: "Contact me at private@example.com")
        XCTAssertEqual(session.notice, .privateNote)
        session.choose("card")
        if let deck = session.perspectives.values.first { session.turn(deck) }
        session.send(starter: "I am not safe.")
        session.choose("card")
        XCTAssertTrue(session.support)
        XCTAssertFalse(session.busy)
        XCTAssertTrue(spy.requests.isEmpty)
    }

    @MainActor func testOfferIsOneDecisionAndCannotOverrideLocalDecline() async throws {
        let spy = EchoProviderSpy()
        spy.replies = [
            .success(.reply(kind: "offer", text: "Would another angle help?")),
            .success(.reply(kind: "offer", text: "Forbidden offer")),
            .success(.reply(kind: "listen", text: "I can listen."))
        ]
        let session = open(spy)
        session.send(starter: "I am thinking about my studio")
        try await waitFor { !session.busy }
        XCTAssertEqual(session.actions, ["card", "continue", "decline"])
        session.choose("continue")
        session.send(starter: "I want to bring my whole team")
        try await waitFor { !session.busy }
        XCTAssertFalse(try XCTUnwrap(spy.requests.last).allowOffer)
        XCTAssertFalse(session.actions.contains("card"))
        session.send(starter: "I have more to say.")
        try await waitFor { !session.busy }
        XCTAssertEqual(session.actions, ["listen"])
        XCTAssertFalse(session.listening)
        session.choose("listen")
        XCTAssertTrue(session.listening)
        XCTAssertEqual(spy.requests.count, 3)
    }

    @MainActor func testCardUsesFrozenContextAndKeepsExactFaceAcrossFallback() async throws {
        let spy = EchoProviderSpy()
        spy.replies = [
            .success(.reply(kind: "talk", text: "What would change?")),
            .success(.card(index: 3, insight: "An idea can start small.", question: "Which detail stays with you?")),
            .success(.reply(kind: "talk", text: "What matters here?")),
            .failure(.timeout)
        ]
        let session = open(spy)
        session.send(starter: "I want to start a studio")
        try await waitFor { !session.busy }
        session.choose("card")
        let deck = try XCTUnwrap(session.perspectives.values.first)
        XCTAssertEqual(spy.requests.count, 1)
        session.turn(deck)
        session.turn(deck)
        try await waitFor { !session.busy }
        let card = try XCTUnwrap(deck.card)
        XCTAssertEqual(card.title, "The Spark")
        XCTAssertEqual(card.question, "Which detail stays with you?")
        XCTAssertTrue(session.keep(card))
        session.send(starter: "Another subject entirely")
        try await waitFor { !session.busy }
        XCTAssertTrue(spy.requests[2].turns.contains { $0.role == "assistant" && $0.text.contains(card.question) })
        session.turn(deck)
        try await waitFor { !session.busy }
        XCTAssertEqual(spy.requests.count, 4)
        XCTAssertEqual(spy.requests[1].task, "card")
        XCTAssertEqual(spy.requests[1].turns, spy.requests[3].turns)
        XCTAssertEqual(spy.requests[3].used, [3])
        XCTAssertNotEqual(deck.card?.index, card.index)
        XCTAssertEqual(session.gems.map(\.card), [card])
        XCTAssertEqual(session.notice, .offline)
    }

    @MainActor func testAnotherQuestionRejectsRepeatedWordsUnderAnotherIndex() throws {
        let session = open(EchoProviderSpy())
        session.choose("card")
        let deck = try XCTUnwrap(session.activeCard)
        XCTAssertNotNil(deck.accept(index: 1, insight: "An observation.", question: "What do you miss?"))
        XCTAssertNil(deck.accept(index: 3, insight: "Another observation.", question: " What do   YOU miss? "))
        XCTAssertNotEqual(deck.reveal().question, "What do you miss?")
    }

    @MainActor func testRefusalAndSupportNeverBecomeGeneratedCards() async throws {
        for result: Result<EchoResult, EchoFailure> in [.failure(.refused), .success(.reply(kind: "support", text: "untrusted"))] {
            let spy = EchoProviderSpy()
            spy.replies = [.success(.reply(kind: "talk", text: "What matters?")), result]
            let session = open(spy)
            session.send(starter: "I need clarity")
            try await waitFor { !session.busy }
            session.choose("card")
            let cover = try XCTUnwrap(session.perspectives.values.first)
            session.turn(cover)
            try await waitFor { !session.busy }
            XCTAssertNil(cover.card)
            XCTAssertTrue(session.perspectives.isEmpty)
            XCTAssertTrue(session.gems.isEmpty)
            XCTAssertEqual(spy.requests.count, 2)
            if case .failure = result { XCTAssertEqual(session.notice, .refused) }
            else {
                XCTAssertTrue(session.support)
                guard case .reply(let text) = session.messages.last?.content else { return XCTFail("Missing support") }
                XCTAssertEqual(text, EchoPolicy.supportText(language: "en"))
            }
        }
    }

    @MainActor func testSessionAndBudgetFailuresDoNotSilentlyResend() async throws {
        for failure: EchoFailure in [.unauthorized, .rateLimited] {
            let spy = EchoProviderSpy()
            spy.replies = [.failure(failure)]
            let session = open(spy)
            session.draft = "Still editing"
            session.send(starter: "I am torn between red and blue")
            try await waitFor { !session.busy }
            XCTAssertFalse(session.aiEnabled)
            XCTAssertEqual(session.messages.count, 2)
            XCTAssertEqual(session.draft, "Still editing")
            session.send(starter: "Next message")
            XCTAssertEqual(spy.requests.count, 1)
        }
    }

    @MainActor func testRevocationBackgroundEndAndReplacementDiscardLateProvider() async throws {
        for event in ["revoke", "background", "back", "end", "replace"] {
            let spy = EchoProviderSpy()
            spy.pause = true
            var current = true
            let session = open(spy, current: { current })
            session.send(starter: "A thought")
            try await waitFor { spy.pending != nil }
            session.draft = "Next draft"
            switch event {
            case "revoke": session.setAI(false)
            case "background": session.cancelAI()
            case "back": session.backToZap()
            case "end": session.end()
            default: current = false
            }
            spy.pending?.resume(returning: .reply(kind: "offer", text: "Late response"))
            spy.pending = nil
            try await Task.sleep(for: .milliseconds(15))
            XCTAssertFalse(session.busy)
            XCTAssertTrue(session.actions.isEmpty)
            XCTAssertEqual(session.messages.count, session.ended ? 0 : 1)
            XCTAssertEqual(session.draft, session.ended ? "" : "Next draft")
            XCTAssertEqual(session.ended, ["replace", "end"].contains(event))
        }
    }

    func testBoundedRecentSuffixAccountsForUTF16AndWireEscaping() throws {
        var context = EchoAIContext()
        for i in 0..<15 { context.record("Message \(i)") }
        XCTAssertEqual(context.turns.count, 12)
        XCTAssertEqual(context.turns.first?.text, "Message 3")
        for _ in 0..<6 { context.record(String(repeating: "😀", count: 1600)) }
        XCTAssertEqual(context.turns.count, 4)
        for _ in 0..<6 { context.record(String(repeating: "\u{0001}", count: 3200)) }
        let request = try XCTUnwrap(context.request(language: "de"))
        XCTAssertLessThanOrEqual(try request.validatedBody().count, 48 * 1024)
        XCTAssertEqual(request.turns.count, 2)
    }
}
#endif
