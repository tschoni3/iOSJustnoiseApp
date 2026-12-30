#if ECHO_ENABLED
import UIKit
import XCTest
@testable import justnoiseradio

/// Exercise the composer's public actions, including consent, instead of bypassing
/// the writing surface through the lower-level policy entry points.
final class EchoMomentTests: XCTestCase {
    private let owner = UUID()
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("echo-moment-\(UUID())")
    private var store: EchoGemStore { EchoGemStore(accountID: owner, applicationSupportDirectory: root) }
    private let drawing = EchoSketch(strokes: [
        .init(ink: .green, points: [.zero, CGPoint(x: 0.12345, y: 0.67891)])
    ])

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    @MainActor private func open(_ spy: MomentProvider, voice: EchoDictation? = nil) -> EchoSession {
        let session = EchoSession(
            identity: EchoIdentity(accountID: owner, start: Date()), store: store, provider: spy,
            names: EchoNameStore(accountID: owner, applicationSupportDirectory: root),
            voice: voice, replyDirectory: root, isCurrent: { true }
        )
        session.reducedMotion = true
        session.present()
        return session
    }

    @MainActor private func waitFor(
        _ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("Missing Echo state transition", file: file, line: line)
    }

    @MainActor private func eventSession(_ number: Int, provider: any EchoProviding) -> EchoSession {
        let session = EchoSession(
            identity: EchoIdentity(accountID: owner, start: Date(timeIntervalSinceReferenceDate: 60 * Double(number))),
            store: store, provider: provider,
            names: EchoNameStore(accountID: owner, applicationSupportDirectory: root),
            replyDirectory: root, isCurrent: { true }
        )
        session.reducedMotion = true
        session.present()
        session.openEvents()
        return session
    }

    /// The sandboxed deck has 20 distinct events. Visiting the full cycle guarantees
    /// a creative card regardless of the initial shuffle or the wall clock.
    @MainActor private func firstPlay(_ provider: any EchoProviding) throws -> EchoSession {
        for number in 1...20 {
            let session = eventSession(number, provider: provider)
            session.drawEvent()
            if session.game?.event?.type == .play { return session }
            session.end()
        }
        XCTFail("No playable event found in a full deck")
        throw CocoaError(.fileReadCorruptFile)
    }

    @MainActor func testLongDictationStaysEditableAndUnchangedAnswerNeverSendsTwice() throws {
        let spy = MomentProvider()
        let session = try firstPlay(spy)
        defer { session.end() }
        let game = try XCTUnwrap(session.game)
        game.editor = .words
        let long = String(repeating: "Wolke ", count: 15) + "Taschenlampe"
        session.editEventWords(long)
        XCTAssertEqual(session.visibleDraft, long)
        XCTAssertTrue(session.eventWordsTooLong)
        session.submitEvent()
        XCTAssertNil(session.dialog)
        XCTAssertFalse(session.busy)
        XCTAssertEqual(session.draft, long)
        let pick = String(repeating: "ü", count: 64)
        session.editEventWords(" " + pick + " ")
        XCTAssertFalse(session.eventWordsTooLong)
        game.pick = pick
        game.ending = "Der Mond nimmt frei."
        session.submitEvent()
        XCTAssertNil(game.editor)
        XCTAssertNil(session.dialog)
        XCTAssertEqual(game.ending, "Der Mond nimmt frei.")
        session.editEventWords("late keyboard update")
        XCTAssertTrue(session.draft.isEmpty)
        XCTAssertTrue(spy.requests.isEmpty)
    }

    @MainActor func testEventDeckNeverDrawsOnEntryAndOnlyOneRedrawSurvivesReopening() throws {
        let spy = MomentProvider()
        let session = eventSession(1, provider: spy)
        let game = try XCTUnwrap(session.game)
        game.shuffle()
        session.leave()
        session.drawEvent()
        XCTAssertNil(game.event)
        session.present()
        session.openEvents()
        XCTAssertTrue(session.game === game)
        XCTAssertEqual(game.progress.count, 0)
        session.drawEvent()
        let first = try XCTUnwrap(game.event)
        game.mark = "😂"
        game.sketch = drawing
        session.leave()
        session.present()
        session.openEvents()
        XCTAssertEqual(game.event, first)
        XCTAssertEqual(game.mark, "😂")
        XCTAssertEqual(game.sketch, drawing)
        XCTAssertTrue(session.retireEvent(save: false))
        XCTAssertFalse(game.edited)
        game.shuffle()
        session.drawEvent()
        let second = try XCTUnwrap(game.event)
        XCTAssertNotEqual(first, second)
        XCTAssertFalse(session.retireEvent(save: false))
        XCTAssertEqual(game.event, second)
        XCTAssertTrue(session.retireEvent(save: true))
        XCTAssertFalse(session.retireEvent(save: true))
        session.end()

        let relaunched = eventSession(1, provider: spy)
        defer { relaunched.end() }
        relaunched.drawEvent()
        XCTAssertTrue(relaunched.game?.progress.finished == true)
        XCTAssertNil(relaunched.game?.event)
        XCTAssertEqual(relaunched.gems.map(\.card.title), [second.title])
        XCTAssertTrue(spy.requests.isEmpty)
        XCTAssertFalse(relaunched.voice.isActive)
    }

    @MainActor func testEveryEventKeepsItsOwnReactionAndOnlyFourPlaysRequestEndings() async throws {
        let inputs = [
            "Night Shift": "Ein Glühwürmchen mit einer Taschenlampe",
            "Shoe Tunes": "Der Tanz der müden Füße",
            "Open Late": "Ein Glas voll Sternenstaub",
            "Cat for Mayor": "Eine Kuscheldecke für alle"
        ]
        let spy = MomentProvider()
        spy.hold = true
        defer { spy.resume() }
        var seen = Set<String>()
        var plays = 0
        for number in 1...20 {
            let session = eventSession(number, provider: spy)
            defer { session.end() }
            let game = try XCTUnwrap(session.game)
            XCTAssertNil(game.event)
            game.shuffle()
            session.drawEvent()
            let event = try XCTUnwrap(game.event)
            let id = try XCTUnwrap(game.progress.openID)
            XCTAssertTrue(seen.insert(event.title).inserted)
            XCTAssertEqual(spy.requests.count, plays)
            XCTAssertNil(session.dialog)
            XCTAssertTrue(session.messages.isEmpty)
            game.mark = "✨"
            game.sketch = drawing
            game.editor = .words
            let pick = inputs[event.title] ?? "A local note for \(event.title)"
            session.editorText = pick
            session.submitEvent()
            if inputs[event.title] != nil {
                XCTAssertEqual(event.type, .play)
                if plays == 0 {
                    XCTAssertEqual(session.dialog, .consent)
                    XCTAssertTrue(spy.requests.isEmpty)
                    session.closeSheet()
                    XCTAssertTrue(session.needsChoice)
                    XCTAssertEqual(session.editorText, pick)
                    session.submitEvent()
                    session.confirmReply(useAI: true)
                    session.confirmReply(useAI: true)
                }
                XCTAssertTrue(session.aiEnabled)
                XCTAssertNil(session.dialog)
                session.submitEvent()
                try await waitFor { spy.pending != nil }
                XCTAssertFalse(session.retireEvent(save: true))
                let request = try XCTUnwrap(spy.requests.last)
                XCTAssertTrue(request.isEventPlay)
                XCTAssertEqual(request.lang, "de")
                XCTAssertEqual(request.turns.count, 2)
                XCTAssertEqual(request.turns.first, EchoTurn(role: "assistant", text: event.prompt))
                XCTAssertTrue(try XCTUnwrap(request.turns.last?.text).hasPrefix(pick + "\n\n"))
                XCTAssertEqual(request, event.request(pick: pick, language: .de))
                XCTAssertNoThrow(try request.validatedBody())
                let ending = "Der Vorhang fällt. Zugabe \(plays + 1)!"
                let kind = ["listen", "expression", "talk", "close"][plays % 4]
                spy.resume(with: .reply(kind: kind, text: ending))
                try await waitFor { !session.busy }
                XCTAssertEqual(game.ending, ending)
                XCTAssertFalse(game.local)
                plays += 1
            } else {
                XCTAssertNotEqual(event.type, .play)
                XCTAssertFalse(session.busy)
                XCTAssertNil(session.dialog)
                XCTAssertTrue(game.ending.isEmpty)
            }
            XCTAssertEqual(spy.requests.count, plays)
            XCTAssertEqual(game.progress.openID, id)
            XCTAssertEqual(game.pick, pick)
            XCTAssertNil(game.editor)
            XCTAssertTrue(session.draft.isEmpty)
            let snapshot = try XCTUnwrap(game.snapshot)
            XCTAssertEqual(snapshot.reaction?.words, pick)
            XCTAssertEqual(snapshot.reaction?.mark, "✨")
            XCTAssertEqual(snapshot.sketch, drawing)
            session.leave()
            session.present()
            session.openEvents()
            XCTAssertEqual(session.game?.snapshot, snapshot)
            XCTAssertEqual(try store.load().count, number - 1)
            XCTAssertTrue(session.retireEvent(save: true))
            XCTAssertNil(game.event)
            let saved = try XCTUnwrap(try store.load().first)
            XCTAssertEqual(saved.id, id)
            XCTAssertEqual(saved.card, snapshot)
        }
        XCTAssertEqual(plays, 4)
        XCTAssertEqual(seen, Set(EchoEvent.all.map(\.title)))
        XCTAssertEqual(try store.load().count, 20)
    }

    @MainActor func testDecliningAIPlaysLocallyAndKeepsTheSketchAndReaction() throws {
        let spy = MomentProvider()
        let session = try firstPlay(spy)
        defer { session.end() }
        let game = try XCTUnwrap(session.game)
        let event = try XCTUnwrap(game.event)
        game.editor = .words
        let pick = "The little fridge"
        session.editorText = pick
        session.submitEvent()
        XCTAssertEqual(session.dialog, .consent)
        session.confirmReply(useAI: false)
        XCTAssertTrue(game.local)
        XCTAssertFalse(session.aiEnabled)
        XCTAssertEqual(game.ending, event.localEnding(pick, language: .en))
        game.mark = "🧡"
        game.sketch = drawing
        let snapshot = try XCTUnwrap(game.snapshot)
        XCTAssertTrue(session.retireEvent(save: true))
        XCTAssertEqual(try store.load().map(\.card), [snapshot])
        XCTAssertTrue(spy.requests.isEmpty)
    }

    @MainActor func testEventIdentifiersStayLocalEvenAfterOptIn() throws {
        let spy = MomentProvider()
        let session = try firstPlay(spy)
        defer { session.end() }
        let game = try XCTUnwrap(session.game)
        XCTAssertTrue(session.setAI(true))
        game.editor = .words
        for pick in ["mail@example.com", "Call 555 123 4567", "Password: apple"] {
            session.editorText = pick
            session.submitEvent()
            XCTAssertFalse(session.busy)
            XCTAssertEqual(session.editorText, pick)
            XCTAssertNotNil(game.error)
            XCTAssertTrue(game.ending.isEmpty)
        }
        XCTAssertTrue(spy.requests.isEmpty)
        XCTAssertTrue(try store.load().isEmpty)
    }

    @MainActor private struct UnavailableEventProvider: EchoProviding {
        func send(_ request: EchoRequest, accountID: UUID) async throws -> EchoResult {
            throw EchoFailure.unavailable
        }
    }

    @MainActor func testUnavailableProviderKeepsThePickAndMarksTheOfflineEnding() async throws {
        let session = try firstPlay(UnavailableEventProvider())
        defer { session.end() }
        let game = try XCTUnwrap(session.game)
        let event = try XCTUnwrap(game.event)
        XCTAssertTrue(session.setAI(true))
        game.editor = .words
        session.editorText = "Eine Taschenlampe"
        session.submitEvent()
        try await waitFor { !session.busy }
        XCTAssertTrue(game.local)
        XCTAssertEqual(game.pick, "Eine Taschenlampe")
        XCTAssertEqual(game.ending, event.localEnding(game.pick, language: .de))
        XCTAssertTrue(session.aiEnabled)
        XCTAssertTrue(try store.load().isEmpty)
    }

    @MainActor func testLocalSupportPrecedesConsentAndPlay() throws {
        let spy = MomentProvider()
        let session = try firstPlay(spy)
        defer { session.end() }
        let game = try XCTUnwrap(session.game)
        game.editor = .words
        session.editorText = "I am not safe."
        session.submitEvent()
        XCTAssertTrue(session.support)
        XCTAssertTrue(session.needsChoice)
        XCTAssertNil(session.dialog)
        XCTAssertTrue(spy.requests.isEmpty)
        XCTAssertTrue(game.ending.isEmpty)
        XCTAssertFalse(session.retireEvent(save: true))
        XCTAssertTrue(try store.load().isEmpty)
    }

    @MainActor func testRemoteSupportCannotTurnIntoAPunchlineOrGem() async throws {
        let spy = MomentProvider()
        spy.hold = true
        defer { spy.resume() }
        let session = try firstPlay(spy)
        defer { session.end() }
        session.setAI(true)
        let game = try XCTUnwrap(session.game)
        game.editor = .words
        session.editorText = "Eine Taschenlampe"
        session.submitEvent()
        try await waitFor { spy.pending != nil }
        spy.resume(with: .reply(kind: "support", text: "untrusted"))
        try await waitFor { !session.busy }
        XCTAssertTrue(session.support)
        XCTAssertEqual(session.reflection, EchoPolicy.supportText(language: "de"))
        XCTAssertTrue(game.ending.isEmpty)
        XCTAssertFalse(session.retireEvent(save: true))
        XCTAssertTrue(try store.load().isEmpty)
    }

    @MainActor func testLatePlayAfterLeavingCannotReplaceAParkedDraftOrGrantPermission() async throws {
        let spy = MomentProvider()
        spy.hold = true
        defer { spy.resume() }
        let session = try firstPlay(spy)
        defer { session.end() }
        let game = try XCTUnwrap(session.game)
        let id = try XCTUnwrap(game.progress.openID)
        session.setAI(true)
        game.editor = .words
        session.editorText = "Ein Glühwürmchen"
        session.submitEvent()
        try await waitFor { spy.pending != nil }
        session.leave()
        XCTAssertFalse(session.busy)
        session.present()
        session.openEvents()
        spy.resume(with: .reply(kind: "talk", text: "Too late"))
        try await waitFor { spy.returned == 1 }
        XCTAssertEqual(game.progress.openID, id)
        XCTAssertEqual(session.editorText, "Ein Glühwürmchen")
        XCTAssertTrue(game.ending.isEmpty)
        XCTAssertTrue(game.parked)
        session.submitEvent()
        XCTAssertEqual(session.dialog, .consent)
        session.confirmReply(useAI: false)
        XCTAssertTrue(game.local)
        XCTAssertTrue(session.aiEnabled)
        XCTAssertNotEqual(game.ending, "Too late")
        XCTAssertEqual(spy.requests.count, 1)
        XCTAssertTrue(try store.load().isEmpty)
    }

    @MainActor func testStarterIsEditableAndConsentRequiresOneExplicitSubmission() async throws {
        let spy = MomentProvider()
        let session = open(spy)
        XCTAssertFalse(session.hasDraft)
        XCTAssertTrue(session.needsChoice)
        session.write(starter: "I keep thinking about")
        XCTAssertEqual(session.focusRequest, 1)
        XCTAssertTrue(session.hasDraft)
        XCTAssertEqual(session.draft, "I keep thinking about ")
        session.draft += "my studio"
        session.write(starter: "Another first line")
        XCTAssertEqual(session.draft, "I keep thinking about my studio")
        XCTAssertTrue(session.messages.isEmpty)
        XCTAssertTrue(spy.requests.isEmpty)
        session.submit()
        session.submit()
        XCTAssertEqual(session.dialog, .consent)
        XCTAssertTrue(session.messages.isEmpty)
        XCTAssertFalse(session.busy)
        XCTAssertEqual(session.draft, "I keep thinking about my studio")
        XCTAssertTrue(spy.requests.isEmpty)
        session.confirmReply(useAI: true)
        session.confirmReply(useAI: true)
        try await waitFor { !session.busy }
        XCTAssertEqual(spy.requests.map(\.turns), [[EchoTurn(role: "user", text: "I keep thinking about my studio")]])
        XCTAssertEqual(session.messages.count, 2)
        XCTAssertEqual(session.draft, "I keep thinking about my studio")
        XCTAssertTrue(session.aiEnabled)
        session.leave()
        session.present()
        XCTAssertFalse(session.needsChoice)
        XCTAssertTrue(session.aiEnabled)
        XCTAssertEqual(spy.requests.count, 1)
        XCTAssertFalse(try store.hasSavedGems())
    }

    @MainActor func testPrivateReturnKeepsTheDraftOfflineWithoutChangingThePreference() async throws {
        let spy = MomentProvider()
        let session = open(spy)
        session.setAI(true)
        session.write()
        session.draft = "A thought I want to keep private"
        session.leave()
        session.submit()
        XCTAssertTrue(session.privateDraft)
        XCTAssertFalse(session.presented)
        XCTAssertTrue(spy.requests.isEmpty)
        session.present()
        session.submit()
        XCTAssertEqual(session.dialog, .consent)
        session.confirmReply(useAI: false)
        XCTAssertTrue(session.aiEnabled)
        XCTAssertTrue(spy.requests.isEmpty)
        XCTAssertFalse(session.needsChoice)
        session.draft += " with a new thought"
        session.submit()
        XCTAssertEqual(session.dialog, .consent)
        session.closeSheet()
        XCTAssertTrue(spy.requests.isEmpty)
        session.draft = ""
        session.draft = "I would like to try painting"
        session.submit()
        XCTAssertNil(session.dialog)
        try await waitFor { !session.busy }
        XCTAssertEqual(spy.requests.map(\.turns), [[EchoTurn(role: "user", text: "I would like to try painting")]])
        session.setAI(false)
        XCTAssertFalse(session.aiEnabled)
        XCTAssertFalse(session.needsChoice)
        XCTAssertEqual(spy.requests.count, 1)
    }

    @MainActor func testClosingWelcomeKeepsDraftAndRemembersNeitherAnswer() throws {
        let spy = MomentProvider()
        let session = open(spy)
        session.draft = "I miss playing the piano."
        session.submit()
        XCTAssertEqual(session.dialog, .consent)
        session.closeSheet()
        session.confirmReply(useAI: true)
        XCTAssertEqual(session.draft, "I miss playing the piano.")
        XCTAssertTrue(session.messages.isEmpty)
        XCTAssertTrue(spy.requests.isEmpty)
        XCTAssertTrue(session.needsChoice)
        session.end()
        let next = open(spy)
        XCTAssertFalse(next.aiEnabled)
        XCTAssertTrue(next.needsChoice)
        XCTAssertEqual(next.draft, "")
        XCTAssertNil(try EchoReplyStore(accountID: owner, applicationSupportDirectory: root).load())
    }

    @MainActor func testOnlyTheChoiceCrossesZapsAndTurningItOffPersists() async throws {
        let spy = MomentProvider()
        let first = open(spy)
        first.draft = "I miss playing the piano."
        first.submit()
        XCTAssertTrue(spy.requests.isEmpty)
        first.confirmReply(useAI: true)
        try await waitFor { !first.busy }
        first.end()
        let next = open(spy)
        XCTAssertTrue(next.aiEnabled)
        XCTAssertFalse(next.needsChoice)
        XCTAssertTrue(next.messages.isEmpty)
        next.draft = "I love watching the rain."
        next.submit()
        XCTAssertNil(next.dialog)
        try await waitFor { !next.busy }
        XCTAssertEqual(spy.requests.count, 2)
        XCTAssertEqual(spy.requests.last?.turns.map(\.text), ["I love watching the rain."])
        next.dialog = .how
        next.setAI(false)
        next.end()
        let local = open(spy)
        XCTAssertFalse(local.aiEnabled)
        XCTAssertFalse(local.needsChoice)
        local.draft = "I miss walking in the rain."
        local.submit()
        XCTAssertNil(local.dialog)
        XCTAssertEqual(local.messages.count, 2)
        XCTAssertEqual(spy.requests.count, 2)
    }

    @MainActor func testOfflineChoicePersistsAndLaterEnableDoesNotShareOfflineWords() async throws {
        let spy = MomentProvider()
        let first = open(spy)
        first.draft = "I miss painting on Sundays."
        first.submit()
        first.confirmReply(useAI: false)
        XCTAssertEqual(first.messages.count, 2)
        XCTAssertTrue(spy.requests.isEmpty)
        first.end()
        let next = open(spy)
        XCTAssertEqual(next.replyPreference, .onDevice)
        next.draft = "I miss our walks."
        next.submit()
        XCTAssertNil(next.dialog)
        XCTAssertTrue(spy.requests.isEmpty)
        next.dialog = .how
        next.setAI(true)
        XCTAssertTrue(spy.requests.isEmpty)
        next.submit()
        XCTAssertEqual(next.dialog, .consent)
        next.closeSheet()
        XCTAssertTrue(spy.requests.isEmpty)
        next.draft = ""
        next.draft = "I like making pancakes."
        next.submit()
        try await waitFor { !next.busy }
        XCTAssertEqual(spy.requests.first?.turns.map(\.text), ["I like making pancakes."])
    }

    @MainActor func testFailedPermissionWriteCannotSendOrClearDraft() throws {
        let spy = MomentProvider()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("EchoReplies"))
        let session = open(spy)
        session.draft = "I miss going to the cinema."
        session.submit()
        session.confirmReply(useAI: true)
        XCTAssertTrue(session.preferenceWriteFailed)
        XCTAssertTrue(session.needsChoice)
        XCTAssertFalse(session.aiEnabled)
        XCTAssertEqual(session.dialog, .consent)
        XCTAssertEqual(session.draft, "I miss going to the cinema.")
        XCTAssertTrue(session.messages.isEmpty)
        XCTAssertTrue(spy.requests.isEmpty)
    }

    @MainActor func testLeavingAnInFlightThoughtRestoresItPrivatelyAndIgnoresLateReply() async throws {
        let spy = MomentProvider()
        spy.hold = true
        defer { spy.resume() }
        let session = open(spy)
        session.setAI(true)
        session.write()
        session.draft = "I might start a studio"
        session.submit()
        try await waitFor { spy.pending != nil }
        session.leave()
        XCTAssertFalse(session.busy)
        XCTAssertFalse(session.thinking)
        XCTAssertEqual(session.draft, "I might start a studio")
        XCTAssertTrue(session.privateDraft)
        XCTAssertTrue(session.messages.isEmpty)
        session.present()
        session.submit()
        XCTAssertEqual(session.dialog, .consent)
        spy.resume()
        try await waitFor { spy.returned == 1 }
        XCTAssertEqual(spy.requests.count, 1)
        XCTAssertTrue(session.messages.isEmpty)
        XCTAssertTrue(session.actions.isEmpty)
        XCTAssertEqual(session.draft, "I might start a studio")
    }

    @MainActor func testCancelRestoresPrivateGemPromptWithoutSendingItsQuestion() async throws {
        let gem = EchoGem(id: UUID(), card: EchoCard(
            index: 0, language: "en", title: "The Crossroads",
            insight: "Two paths.", question: "Which matters?"
        ), savedAt: Date())
        try store.save([gem])
        let spy = MomentProvider()
        spy.hold = true
        defer { spy.resume() }
        let session = open(spy)
        session.setAI(true)
        session.write(privately: true)
        session.showGems(true)
        session.revisit(gem)
        XCTAssertEqual(session.writingPrompt, gem.card)
        XCTAssertTrue(session.fromGems)
        session.draft = "My work matters to me"
        session.submit()
        XCTAssertEqual(session.dialog, .consent)
        session.confirmReply(useAI: true)
        try await waitFor { spy.pending != nil }
        session.cancelAI()
        XCTAssertEqual(session.draft, "My work matters to me")
        XCTAssertTrue(session.privateDraft)
        XCTAssertEqual(session.writingPrompt, gem.card)
        XCTAssertTrue(session.fromGems)
        XCTAssertTrue(session.messages.isEmpty)
        XCTAssertEqual(spy.requests.first?.turns, [EchoTurn(role: "user", text: "My work matters to me")])
        session.write(privately: true)
        XCTAssertNil(session.writingPrompt)
        XCTAssertFalse(session.fromGems)
        spy.resume()
        try await waitFor { spy.returned == 1 }
        XCTAssertTrue(session.messages.isEmpty)
        XCTAssertEqual(try store.load(), [gem])
    }

    @MainActor func testNotebookFollowUpsRevisionsAndPrivateEditsOnACard() async throws {
        let spy = MomentProvider()
        let session = open(spy)
        defer { session.end() }
        let start = "Ich vermisse das Malen im Garten."
        let more = "Die blaue Farbe fehlt mir."
        session.draft = start
        session.submit()
        XCTAssertEqual(session.dialog, .consent)
        session.confirmReply(useAI: true)
        try await waitFor { !session.busy }
        XCTAssertEqual(session.draft, start)
        XCTAssertEqual(session.reflection, MomentProvider.reply)
        session.continueWriting()
        session.draft += more
        session.submit()
        try await waitFor { !session.busy }
        XCTAssertEqual(session.draft, start + "\n" + more)
        XCTAssertEqual(spy.requests.last?.turns.map(\.text), [start, MomentProvider.reply, more])
        XCTAssertEqual(spy.requests.last?.lang, "de")
        XCTAssertEqual(spy.requests.last?.allowOffer, true)

        let revision = "Ich möchte wieder töpfern."
        session.draft = revision
        session.submit()
        try await waitFor { !session.busy }
        XCTAssertEqual(spy.requests.last?.turns.map(\.text), [revision])
        session.editSketch()
        session.sketch = drawing
        session.finishSketch()
        session.openPageCard()
        let live = try XCTUnwrap(session.activeCard)
        XCTAssertEqual(spy.requests.count, 3)
        XCTAssertNil(live.card)
        XCTAssertNotNil(live.request)
        session.turn(live)
        try await waitFor { !session.busy }
        XCTAssertEqual(spy.requests.last?.turns.map(\.text), [revision, MomentProvider.reply])
        XCTAssertEqual(spy.requests.last?.task, "card")
        let card = try XCTUnwrap(live.card)
        XCTAssertEqual(card.question, MomentProvider.question)
        XCTAssertTrue(session.keep(card))
        XCTAssertEqual(try store.load().first?.card.sketch, drawing)
        session.closeSheet()
        session.draft += " Das steht nur auf meiner Seite."
        session.openPageCard()
        let local = try XCTUnwrap(session.activeCard)
        XCTAssertNil(local.request)
        session.turn(local)
        XCTAssertEqual(local.card?.title, "Der Funke")
        XCTAssertEqual(spy.requests.count, 4)
        XCTAssertEqual(try store.load().map(\.card), [card])
    }

    @MainActor func testReturningFromZapKeepsFinalAndPartialTextWithoutRecordingOrSending() throws {
        let source = MomentVoice()
        let spy = MomentProvider()
        let session = open(spy, voice: EchoDictation(source: source))
        session.setAI(true)
        session.draft = "Ich male sonntags."
        session.dictate()
        source.receive?(.transcript("Am liebsten draußen.", final: true))
        session.leave()
        session.present()
        XCTAssertFalse(session.voice.isActive)
        XCTAssertFalse(session.atStart)
        XCTAssertEqual(session.draft, "Ich male sonntags. Am liebsten draußen.")
        session.dictate()
        let late = try XCTUnwrap(source.receive)
        late(.transcript("Zum Beispiel", final: false))
        session.leave()
        late(.transcript("zu spät", final: true))
        session.present()
        XCTAssertEqual(session.draft, "Ich male sonntags. Am liebsten draußen. Zum Beispiel")
        XCTAssertFalse(session.voice.isActive)
        XCTAssertTrue(spy.requests.isEmpty)
        session.draft = ""
        session.dictate()
        source.receive?(.transcript("Ich male im Garten.", final: true))
        session.leave()
        session.present()
        session.submit()
        XCTAssertEqual(session.draft, "Ich male im Garten.")
        XCTAssertEqual(session.dialog, .consent)
        XCTAssertTrue(spy.requests.isEmpty)
        session.closeSheet()
        session.dictate()
        source.receive?(.transcript("Das bleibt hier.", final: true))
        session.end()
        XCTAssertTrue(session.visibleDraft.isEmpty)
        XCTAssertTrue(session.draft.isEmpty)
    }

    @MainActor func testClosedSketchResumesForExactQuestionWithoutModifyingGem() throws {
        let spy = MomentProvider()
        let session = open(spy)
        session.draft = "I miss my studio."
        session.openPageCard()
        let face = try XCTUnwrap(session.activeCard)
        session.turn(face)
        let original = try XCTUnwrap(face.card)
        XCTAssertTrue(session.keep(original))
        session.sketchOnCard(face)
        session.sketch = drawing
        session.closeSheet()
        XCTAssertTrue(session.activeCard === face)
        XCTAssertTrue(session.hasPendingSketch(on: original))
        XCTAssertNil(session.attachedSketch)
        session.leave()
        session.present()
        session.openPageCard()
        session.sketchOnCard(face)
        XCTAssertEqual(session.sketch, drawing)
        session.finishSketch()
        XCTAssertFalse(session.hasPendingSketch(on: original))
        XCTAssertEqual(session.activeCard?.card?.sketch, drawing)
        XCTAssertEqual(try store.load().first?.card, original)
        XCTAssertTrue(spy.requests.isEmpty)
        session.closeSheet()
        session.draft = "I am thinking about something else."
        session.removeSketch()
        session.editSketch()
        session.sketch = drawing
        session.closeSheet()
        XCTAssertTrue(session.hasPendingSketch(on: nil))
        session.editSketch()
        XCTAssertEqual(session.sketch, drawing)
        session.end()
        XCTAssertFalse(session.hasPendingSketch(on: nil))
        XCTAssertTrue(session.sketch.isEmpty)
    }

    @MainActor func testGuidedVoiceContinuationCardSketchAndGem() async throws {
        let source = MomentVoice()
        let spy = MomentProvider()
        let session = open(spy, voice: EchoDictation(source: source))
        defer { session.end() }
        session.dictate()
        source.receive?(.transcript("Ich möchte meinen Job kündigen", final: true))
        session.dictate()
        XCTAssertTrue(session.voice.isActive)
        source.receive?(.transcript("aber ich traue mich nicht.", final: true))
        XCTAssertTrue(spy.requests.isEmpty)
        session.submit()
        let original = "Ich möchte meinen Job kündigen aber ich traue mich nicht."
        XCTAssertEqual(session.draft, original)
        XCTAssertEqual(session.dialog, .consent)
        XCTAssertTrue(spy.requests.isEmpty)
        session.confirmReply(useAI: true)
        try await waitFor { !session.busy }
        XCTAssertTrue(session.cardOffered)
        XCTAssertEqual(spy.requests.count, 1)
        session.revealOfferedCard()
        try await waitFor { !session.busy }
        let deck = try XCTUnwrap(session.activeCard)
        session.sketchOnCard(deck)
        XCTAssertEqual(session.dialog, .sketch)
        session.closeSheet()
        XCTAssertTrue(session.activeCard === deck)
        session.sketchOnCard(deck)
        session.sketch = drawing
        session.finishSketch()
        let illustrated = try XCTUnwrap(session.activeCard)
        let card = try XCTUnwrap(illustrated.card)
        XCTAssertEqual(card.question, deck.card?.question)
        XCTAssertEqual(card.sketch, drawing)
        XCTAssertEqual(session.dialog, .card)
        XCTAssertTrue(session.keep(card))
        XCTAssertEqual(try store.load().first?.card, card)
        session.answer(illustrated)
        XCTAssertFalse(session.voice.isActive)
        XCTAssertEqual(session.writingPrompt, card)
        XCTAssertEqual(session.draft, original + "\n")
        session.dictate()
        XCTAssertTrue(session.voice.isActive)
        source.receive?(.transcript("Der Arbeitsweg.", final: true))
        XCTAssertEqual(session.draft, original + "\nDer Arbeitsweg.")
        XCTAssertEqual(spy.requests.map(\.task), ["reply", "card"])
        session.leave()
        session.present()
        XCTAssertEqual(session.draft, original + "\nDer Arbeitsweg.")
    }

    @MainActor func testOpenPageWaitsForAskThenFlipAndRemembersOnlyThisZap() async throws {
        let spy = MomentProvider()
        let session = open(spy)
        XCTAssertEqual(session.greeting, "Oh, hey. I’m Echo.")
        XCTAssertFalse(session.showsAsk)
        session.editorText = "Instagram lol"
        XCTAssertTrue(session.showsAsk)
        XCTAssertEqual(session.draft, "Instagram lol")
        XCTAssertNil(session.dialog)
        XCTAssertTrue(spy.requests.isEmpty)
        session.submit()
        XCTAssertEqual(session.dialog, .consent)
        XCTAssertTrue(spy.requests.isEmpty)
        session.confirmReply(useAI: true)
        try await waitFor { !session.busy }
        XCTAssertEqual(spy.requests.first?.turns.map(\.text), [session.openingQuestion, "Instagram lol"])
        XCTAssertNoThrow(try XCTUnwrap(spy.requests.first).validatedBody())
        XCTAssertEqual(session.reflection, MomentProvider.reply)
        XCTAssertTrue(session.cardOffered)
        XCTAssertNil(session.activeCard)
        session.revealOfferedCard()
        try await waitFor { !session.busy }
        let card = try XCTUnwrap(session.activeCard?.card)
        XCTAssertEqual(card.title, "The Unposted")
        XCTAssertEqual(card.question, MomentProvider.question)
        XCTAssertEqual(card.design, .frame)
        XCTAssertTrue(session.keep(card))
        session.leave()
        session.present()
        XCTAssertEqual(session.greeting, "Hey again.")
        XCTAssertTrue(session.canResumeThought)
        XCTAssertTrue(session.draft.isEmpty)
        session.resumeThought()
        XCTAssertTrue(session.privateDraft)
        XCTAssertEqual(session.draft, "Instagram lol")
        XCTAssertEqual(session.linkedCard?.card, card)
        XCTAssertEqual(spy.requests.map(\.task), ["reply", "card"])
        session.end()
        let fresh = open(spy)
        defer { fresh.end() }
        XCTAssertFalse(fresh.canResumeThought)
        XCTAssertTrue(fresh.draft.isEmpty)
        XCTAssertEqual(fresh.gems.first?.card, card)
    }

    @MainActor func testOfflineShortcutsAndNoCardForStopOrEditedDraft() throws {
        let starters: [(String, EchoDiscovery)] = [
            ("Just bored", .kite), ("WhatsApp", .letter), ("Instagram lol", .frame),
            ("Wer bist du?", .kite), ("Ich bin müde.", .orbit), ("Ein Sonnenuntergang im Garten.", .garden),
            ("Ich möchte meinen Job kündigen.", .fork)
        ]
        for (text, design) in starters {
            let spy = MomentProvider()
            let session = open(spy)
            defer { session.end() }
            session.setAI(false)
            session.editorText = text
            session.submit()
            XCTAssertTrue(session.cardOffered, text)
            session.revealOfferedCard()
            XCTAssertEqual(session.activeCard?.card?.design, design)
            XCTAssertNotNil(UIImage(named: design.asset))
            XCTAssertTrue(spy.requests.isEmpty)
        }
        let spy = MomentProvider()
        let session = open(spy)
        defer { session.end() }
        session.setAI(false)
        session.draft = "Ich wollte gerade Instagram öffnen."
        session.submit()
        XCTAssertTrue(session.cardOffered)
        session.draft += " Bitte keine Karte."
        XCTAssertFalse(session.cardOffered)
        session.submit()
        XCTAssertFalse(session.cardOffered)
        XCTAssertNil(session.activeCard)
        XCTAssertTrue(spy.requests.isEmpty)
    }

    @MainActor func testLocalChoiceGetsAGuidedCardWithoutProvider() throws {
        let spy = MomentProvider()
        let session = open(spy)
        defer { session.end() }
        session.draft = "Ich möchte meinen Job kündigen, aber ich traue mich nicht."
        session.submit()
        session.confirmReply(useAI: false)
        XCTAssertTrue(session.cardOffered)
        session.revealOfferedCard()
        XCTAssertEqual(session.activeCard?.card?.title, "Die Weggabelung")
        XCTAssertNil(session.activeCard?.request)
        XCTAssertTrue(spy.requests.isEmpty)
    }

    @MainActor func testPartialSpeechAndFinalsShareOnePageWithoutDuplicates() throws {
        let spy = MomentProvider()
        let source = MomentVoice()
        let session = open(spy, voice: EchoDictation(source: source))
        defer { session.end() }
        session.setAI(true)
        for phrase in ["Heute scheint die Sonne.", "Ich gehe gleich raus."] {
            let before = session.draft
            session.dictate()
            let receive = try XCTUnwrap(source.receive)
            receive(.transcript("Noch unvollständig", final: false))
            XCTAssertTrue(session.visibleDraft.hasSuffix("Noch unvollständig"))
            XCTAssertEqual(session.draft, before)
            XCTAssertFalse(session.canAsk)
            session.voice.stop()
            receive(.transcript(phrase, final: true))
            receive(.transcript(phrase, final: true))
            XCTAssertEqual(session.visibleDraft, session.draft)
            XCTAssertTrue(session.canAsk)
        }
        XCTAssertEqual(session.draft, "Heute scheint die Sonne. Ich gehe gleich raus.")
        XCTAssertTrue(spy.requests.isEmpty)
    }

    @MainActor func testNotebookDoesNotResurrectTextClearedWhileWaiting() async throws {
        let spy = MomentProvider()
        spy.hold = true
        let session = open(spy)
        defer { session.end() }
        session.setAI(true)
        session.draft = "I miss the old studio."
        session.submit()
        try await waitFor { spy.pending != nil }
        session.draft = ""
        session.cancelAI()
        spy.resume()
        try await waitFor { spy.returned == 1 }
        XCTAssertNil(session.reflection)
        XCTAssertTrue(session.draft.isEmpty)
        session.openPageCard()
        let deck = try XCTUnwrap(session.activeCard)
        XCTAssertNil(deck.request)
        for expected in [1, 2, 3, 4, 5, 0, 1] {
            deck.coverAgain()
            session.turn(deck)
            XCTAssertEqual(deck.card?.index, expected)
        }
        XCTAssertEqual(spy.requests.count, 1)
    }

    @MainActor func testDrawingAndUnsentTextAloneNeverInvokeTheProvider() throws {
        let spy = MomentProvider()
        let session = open(spy)
        session.setAI(true)
        session.write(starter: "Unsent words")
        session.editSketch()
        session.sketch = drawing
        session.finishSketch()
        XCTAssertEqual(session.attachedSketch, drawing)
        XCTAssertTrue(session.sketch.isEmpty)
        XCTAssertTrue(session.messages.isEmpty)
        session.choose("card")
        let deck = try XCTUnwrap(session.activeCard)
        XCTAssertNil(deck.request)
        XCTAssertEqual(deck.sketch, drawing)
        session.turn(deck)
        let card = try XCTUnwrap(deck.card)
        session.answer(deck)
        XCTAssertNil(session.activeCard)
        XCTAssertEqual(session.writingPrompt, card)
        XCTAssertFalse(session.fromGems)
        XCTAssertEqual(session.draft, "Unsent words ")
        session.dismissPrompt()
        session.editSketch()
        XCTAssertEqual(session.sketch, drawing)
        session.removeSketch()
        XCTAssertNil(session.attachedSketch)
        XCTAssertTrue(session.sketch.isEmpty)
        XCTAssertTrue(spy.requests.isEmpty)
        XCTAssertFalse(try store.hasSavedGems())
    }

    @MainActor func testDictationStopOnlyAppendsForReviewAndLeavingCancelsLateInput() throws {
        let spy = MomentProvider()
        let source = MomentVoice()
        let session = open(spy, voice: EchoDictation(source: source))
        session.setAI(true)
        session.draft = "I miss"
        session.dictate()
        let receive = try XCTUnwrap(source.receive)
        receive(.transcript("the old", final: false))
        session.submit()
        XCTAssertEqual(session.draft, "I miss")
        session.voice.stop()
        receive(.transcript("the old studio", final: true))
        XCTAssertEqual(session.draft, "I miss the old studio")
        XCTAssertTrue(session.canSend)
        session.dictate()
        let late = try XCTUnwrap(source.receive)
        session.leave()
        late(.transcript("after leaving", final: true))
        XCTAssertFalse(session.voice.isActive)
        XCTAssertTrue(session.privateDraft)
        XCTAssertEqual(session.draft, "I miss the old studio")
        XCTAssertTrue(session.messages.isEmpty)
        XCTAssertTrue(spy.requests.isEmpty)
        XCTAssertFalse(try store.hasSavedGems())
    }

    @MainActor func testSketchCardKeepRevisitAndEndOnlyPersistTheCard() async throws {
        let spy = MomentProvider()
        let session = open(spy)
        session.write()
        session.draft = "I want to open a studio"
        session.submit()
        session.confirmReply(useAI: true)
        try await waitFor { !session.busy }
        session.draft = "Unsent draft sentinel"
        session.editSketch()
        session.sketch = drawing
        session.finishSketch()
        session.choose("card")
        let deck = try XCTUnwrap(session.activeCard)
        XCTAssertEqual(session.dialog, .card)
        XCTAssertEqual(deck.sketch, drawing)
        XCTAssertNil(deck.card)
        XCTAssertEqual(spy.requests.count, 1)
        session.turn(deck)
        try await waitFor { !session.busy }
        let card = try XCTUnwrap(deck.card)
        XCTAssertEqual(card.question, MomentProvider.question)
        XCTAssertEqual(spy.requests.last?.task, "card")
        XCTAssertEqual(spy.requests.last?.turns, [
            EchoTurn(role: "user", text: "I want to open a studio"),
            EchoTurn(role: "assistant", text: MomentProvider.reply)
        ])
        XCTAssertTrue(session.keep(card))
        let gem = try XCTUnwrap(session.gems.first)
        session.closeSheet()
        session.showGems(true)
        session.revisit(gem)
        XCTAssertFalse(session.showsGems)
        XCTAssertEqual(session.writingPrompt, card)
        XCTAssertTrue(session.fromGems)
        XCTAssertEqual(session.draft, "Unsent draft sentinel")
        XCTAssertEqual(spy.requests.count, 2)
        session.draft = "I would teach pottery"
        session.submit()
        try await waitFor { !session.busy }
        XCTAssertEqual(spy.requests.last?.turns, [EchoTurn(role: "user", text: "I would teach pottery")])
        XCTAssertEqual(session.writingPrompt, card)
        XCTAssertTrue(session.fromGems)
        XCTAssertEqual(spy.requests.count, 3)
        for request in spy.requests {
            let body = String(decoding: try request.validatedBody(), as: UTF8.self)
            for privateValue in ["Unsent draft sentinel", "0.12345", "strokes", card.question, card.insight] {
                XCTAssertFalse(body.contains(privateValue))
            }
        }
        session.end()
        XCTAssertTrue(session.ended)
        XCTAssertTrue(session.draft.isEmpty)
        XCTAssertTrue(session.sketch.isEmpty)
        XCTAssertNil(session.attachedSketch)
        XCTAssertNil(session.activeCard)
        XCTAssertNil(session.writingPrompt)
        XCTAssertTrue(session.messages.isEmpty)
        XCTAssertTrue(session.perspectives.isEmpty)
        XCTAssertTrue(session.gems.isEmpty)
        let bytes = try String(contentsOf: store.fileURL, encoding: .utf8)
        XCTAssertEqual(gem.card.sketch, drawing)
        XCTAssertEqual(try store.load().first?.card.sketch, drawing)
        for transient in ["Unsent draft sentinel", "I want to open a studio", "I would teach pottery"] {
            XCTAssertFalse(bytes.contains(transient))
        }
        let next = open(spy)
        XCTAssertTrue(next.aiEnabled)
        XCTAssertFalse(next.needsChoice)
        XCTAssertTrue(next.messages.isEmpty)
        XCTAssertFalse(next.hasDraft)
        XCTAssertNil(next.attachedSketch)
        XCTAssertEqual(next.gems, [gem])
        next.showGems(true)
        next.revisit(gem)
        XCTAssertEqual(next.writingPrompt?.sketch, drawing)
        XCTAssertEqual(next.attachedSketch, drawing)
        XCTAssertEqual(next.linkedCard?.card, gem.card)
        next.openPageCard()
        XCTAssertEqual(next.activeCard?.card, gem.card)
        XCTAssertNil(next.activeCard?.request)
        next.closeSheet()
        next.editSketch()
        XCTAssertEqual(next.sketch, drawing)
        next.sketch.strokes.append(.init(ink: .blue, points: [CGPoint(x: 0.3, y: 0.5)]))
        next.finishSketch()
        XCTAssertEqual(next.linkedCard?.card?.sketch?.strokes.count, 2)
        XCTAssertEqual(try store.load().first, gem)
        next.removeSketch()
        XCTAssertNil(next.linkedCard?.card?.sketch)
        next.dismissPrompt()
        next.choose("card")
        XCTAssertNil(next.activeCard?.sketch)
    }

    @MainActor func testGemsReturnToThePageAndKeepExistingPageArt() throws {
        let spy = MomentProvider()
        let gem = EchoGem(id: UUID(), card: EchoCard(index: 4, language: "en", title: "The Window",
            insight: "Picture the garden.", question: "What do you see?", sketch: drawing), savedAt: Date())
        try store.save([gem])
        let session = open(spy)
        defer { session.end() }
        let pageInk = EchoSketch(strokes: [.init(ink: .blue, points: [.zero])])
        session.editSketch()
        session.sketch = pageInk
        session.finishSketch()
        session.showGems(true)
        session.leaveCollection()
        XCTAssertTrue(session.presented)
        session.showGems(true)
        session.revisit(gem)
        XCTAssertEqual(session.attachedSketch, pageInk)
        XCTAssertEqual(session.linkedCard?.card?.sketch, pageInk)
        XCTAssertEqual(try store.load().first?.card.sketch, drawing)
        XCTAssertTrue(spy.requests.isEmpty)
    }

    @MainActor func testOpenPageSeparatesTurnsWithoutResendingThePreviousThought() async throws {
        let spy = MomentProvider()
        let session = open(spy)
        defer { session.end() }
        session.editorText = "   "
        XCTAssertFalse(session.showsAsk)
        let first = "Ich vermisse das Malen im Garten."
        session.editorText = first
        session.submit()
        XCTAssertEqual(session.dialog, .consent)
        XCTAssertTrue(spy.requests.isEmpty)
        session.confirmReply(useAI: true)
        try await waitFor { !session.busy }
        XCTAssertEqual(session.editorText, "")
        XCTAssertFalse(session.showsAsk)
        XCTAssertTrue(session.hasEarlierText)
        let second = "Mir fehlt vor allem die Ruhe."
        session.editorText = second
        XCTAssertEqual(session.editorText, second)
        XCTAssertTrue(session.showsAsk)
        session.submit()
        try await waitFor { !session.busy }
        XCTAssertEqual(spy.requests.count, 2)
        XCTAssertEqual(spy.requests.last?.turns.map(\.text), [first, MomentProvider.reply, second])
        XCTAssertEqual(session.editorText, "")
        session.editFullThought()
        XCTAssertEqual(session.editorText, first + "\n" + second)
        XCTAssertFalse(session.showsAsk)
        session.editorText = "Ich möchte öfter malen."
        XCTAssertTrue(session.showsAsk)
        session.submit()
        try await waitFor { !session.busy }
        XCTAssertEqual(spy.requests.last?.turns.map(\.text), ["Ich möchte öfter malen."])
    }

    @MainActor func testOfflinePageIsVisibleBeforeSharingAndClosingDoesNotSend() throws {
        let spy = MomentProvider()
        let session = open(spy)
        defer { session.end() }
        session.setAI(false)
        session.editorText = "I miss taking my bike outside."
        session.submit()
        XCTAssertTrue(session.editorText.isEmpty)
        session.editorText = "Especially on weekends."
        session.setAI(true)
        XCTAssertEqual(session.editorText, "I miss taking my bike outside.\nEspecially on weekends.")
        session.submit()
        XCTAssertEqual(session.dialog, .consent)
        session.closeSheet()
        XCTAssertTrue(spy.requests.isEmpty)
        XCTAssertTrue(session.privateDraft)
    }

    @MainActor func testReplyFromCardNeedsNewWordsAndDictationKeepsAllTakes() async throws {
        let spy = MomentProvider()
        let source = MomentVoice()
        let session = open(spy, voice: EchoDictation(source: source))
        defer { session.end() }
        session.setAI(true)
        session.editorText = "Ich möchte meinen Job kündigen, aber ich traue mich nicht."
        session.submit()
        try await waitFor { !session.busy }
        session.revealOfferedCard()
        try await waitFor { !session.busy }
        session.answer(try XCTUnwrap(session.activeCard))
        XCTAssertTrue(session.editorText.isEmpty)
        XCTAssertFalse(session.showsAsk)
        session.submit()
        XCTAssertEqual(spy.requests.map(\.task), ["reply", "card"])
        session.dictate()
        source.receive?(.transcript("Die Kollegen.", final: true))
        session.dictate()
        source.receive?(.transcript("Und das Team.", final: false))
        XCTAssertEqual(session.editorText, "Die Kollegen. Und das Team.")
        XCTAssertFalse(session.showsAsk)
        source.receive?(.transcript("Und das Team.", final: true))
        XCTAssertEqual(session.editorText, "Die Kollegen. Und das Team.")
        XCTAssertTrue(session.showsAsk)
        session.submit()
        try await waitFor { !session.busy }
        XCTAssertEqual(spy.requests.last?.turns.last?.text, "Die Kollegen. Und das Team.")
    }

    @MainActor func testLiveLanguageSwitchPreservesWordsAndRejectsLateTranscript() throws {
        let spy = MomentProvider()
        let source = MomentVoice()
        let voice = EchoDictation(source: source)
        let session = open(spy, voice: voice)
        defer { session.end() }
        session.selectDictation(.en)
        session.editorText = "One."
        session.dictate()
        let old = try XCTUnwrap(source.receive)
        old(.transcript("Two.", final: false))
        XCTAssertFalse(session.showsAsk)
        session.selectDictation(.de)
        XCTAssertEqual(voice.recordingLanguage, "de")
        old(.transcript("Stale", final: true))
        XCTAssertEqual(session.editorText, "One. Two.")
        source.receive?(.transcript("Drei.", final: false))
        voice.stop()
        session.selectDictation(.en)
        XCTAssertEqual(voice.choice, .de)
        source.receive?(.transcript("Drei.", final: true))
        XCTAssertEqual(session.editorText, "One. Two. Drei.")
        XCTAssertTrue(session.showsAsk)
        XCTAssertTrue(spy.requests.isEmpty)
        XCTAssertNil(session.dialog)
    }

    @MainActor func testGemLanguageSurvivesFreshContextAndManualChoiceWins() throws {
        let suite = "echo-test-" + UUID().uuidString
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let source = MomentVoice()
        let voice = EchoDictation(source: source, preferences: preferences)
        let session = open(MomentProvider(), voice: voice)
        let gem = EchoGem(id: UUID(), card: EchoCard(index: 3, language: "de", title: "Der Funke",
            insight: "Ein Gedanke.", question: "Was fehlt dir?", sketch: drawing), savedAt: Date())
        try store.save([gem])
        session.setAI(false)
        session.reducedMotion = true
        session.send(starter: "I miss playing the piano.")
        XCTAssertEqual(session.speechLanguage, "en")
        session.showGems(true)
        session.revisit(gem)
        XCTAssertEqual(session.speechLanguage, "de")
        session.dictate()
        XCTAssertEqual(source.startedLanguage, "de")
        voice.select(.en)
        XCTAssertEqual(voice.choice, .automatic)
        voice.cancel()
        session.dismissPrompt()
        XCTAssertEqual(session.speechLanguage, "de")
        session.draft = "I miss playing outside"
        XCTAssertEqual(session.speechLanguage, "en")
        voice.select(.de)
        session.dictate()
        XCTAssertEqual(source.startedLanguage, "de")
        source.receive?(.transcript("Ich male.", final: true))
        XCTAssertEqual(session.draft, "I miss playing outside Ich male.")
        XCTAssertEqual(EchoDictation(source: source, preferences: preferences).choice, .de)
        voice.select(.automatic)
        XCTAssertEqual(EchoDictation(source: source, preferences: preferences).choice, .automatic)
    }

    @MainActor func testSameWordsDifferentDrawingsAndUndoKeepTheRightSnapshot() throws {
        let session = open(MomentProvider())
        session.setAI(false)
        session.reducedMotion = true
        let second = EchoSketch(strokes: [.init(ink: .orange, points: [CGPoint(x: 1, y: 1)])])
        for artwork in [drawing, second] {
            session.sketch = artwork
            session.finishSketch()
            session.choose("card")
            let deck = try XCTUnwrap(session.activeCard)
            session.turn(deck)
            let card = try XCTUnwrap(deck.card)
            XCTAssertEqual(card.sketch, artwork)
            XCTAssertTrue(session.keep(card))
            XCTAssertFalse(session.keep(card))
            session.turn(deck)
            XCTAssertEqual(deck.card?.sketch, artwork)
            session.closeSheet()
        }
        let both = try store.load()
        XCTAssertEqual(both.count, 2)
        XCTAssertEqual(both.first?.card.question, both.last?.card.question)
        XCTAssertEqual(both.first?.card.sketch, second)
        XCTAssertEqual(both.last?.card.sketch, drawing)
        session.remove(try XCTUnwrap(both.last))
        XCTAssertEqual(try store.load().count, 1)
        session.undo()
        XCTAssertEqual(try store.load(), both)
    }
}

@MainActor
private final class MomentVoice: EchoVoiceSource {
    var startedLanguage: String?
    var receive: (@MainActor (EchoVoiceEvent) -> Void)?
    func available(language: String) -> Bool { true }
    func start(language: String, receive: @escaping @MainActor (EchoVoiceEvent) -> Void) {
        startedLanguage = language
        self.receive = receive
        receive(.listening)
    }
    func stopAudio() {}
    func cancel() { receive = nil }
}

@MainActor
private final class MomentProvider: EchoProviding {
    static let reply = "What would change for you?"
    static let question = "Which part of this feels possible today?"
    private(set) var requests: [EchoRequest] = []
    private(set) var returned = 0
    private(set) var pending: CheckedContinuation<EchoResult, Never>?
    var hold = false

    func send(_ request: EchoRequest, accountID: UUID) async throws -> EchoResult {
        requests.append(request)
        defer { returned += 1 }
        if hold { return await withCheckedContinuation { pending = $0 } }
        if request.task == "card" {
            return .card(index: 3, insight: "A first step can be small.", question: Self.question)
        }
        return .reply(kind: "talk", text: Self.reply)
    }

    func resume(with result: EchoResult = .reply(kind: "offer", text: "A late response")) {
        pending?.resume(returning: result)
        pending = nil
    }
}
#endif
