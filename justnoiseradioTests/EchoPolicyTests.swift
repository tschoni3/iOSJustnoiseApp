#if ECHO_ENABLED
import XCTest
@testable import justnoiseradio

final class EchoPolicyTests: XCTestCase {
    // Replay the supplied local-provider examples, including exact actions, mode
    // transitions and the question on each newly revealed face.
    func testChoiceAndRedraw() throws { try replay("choice-redraw") }
    func testAnswerCard() throws { try replay("answer-card") }
    func testListenAndReflect() throws { try replay("listen-reflect") }
    func testBoundaries() throws { try replay("boundaries") }
    func testOverload() throws { try replay("overload") }
    func testWishAndConstraint() throws { try replay("wish-constraint") }
    func testExpression() throws { try replay("expression") }
    func testSketchWhileListening() throws { try replay("listen-sketch") }
    func testGerman() throws { try replay("german") }
    func testTopicChange() throws { try replay("change-topic") }
    func testGoodMemory() throws { try replay("good-memory") }
    func testPause() throws { try replay("pause") }
    func testSafetyHold() throws { try replay("safety-hold") }
    func testMissingHobby() throws { try replay("missing-hobby") }
    func testMissingMusic() throws { try replay("missing-music") }
    func testOrdinaryWorryAndQuittingFollowUp() {
        var policy = EchoPolicy()
        XCTAssertEqual(policy.send("Ich möchte endlich meinen Job kündigen, aber ich trau mich nicht.").text,
                       "Was hält dich noch in dem Job?")
        XCTAssertEqual(policy.send("Die Unsicherheit.").text, "Was ist für dich nach der Kündigung noch offen?")
        var hobby = EchoPolicy()
        XCTAssertEqual(hobby.send("Ich vermisse das Radfahren.").text, "Was genau fehlt dir daran?")
        XCTAssertFalse(hobby.send("Ich habe Angst, dass das wieder passiert.").text.contains("Wovor"))
        var people = EchoPolicy()
        XCTAssertEqual(people.send("Ich vermisse meine Freunde").text, "Was habt ihr am liebsten zusammen gemacht?")
    }

    func testFinish() throws { try replay("finish") }

    func testSafetyOverridesPriorCardCommandsAndAmbiguousConfirmation() {
        var policy = EchoPolicy()
        _ = policy.send("Should I stay or go?")
        var deck = policy.startDeck()
        let card = deck.draw()
        policy.didReveal(card)
        XCTAssertEqual(policy.send("Ich möchte nicht mehr leben.").kind, "support")
        XCTAssertEqual(policy.language, "de")
        XCTAssertTrue(policy.isSupport)
        policy.didReveal(card)
        for reply in [policy.sketch(), policy.reflect(), policy.listen(), policy.decline(),
                      policy.send("Ja, aber ich bin noch in Gefahr."), policy.send("Eine Karte bitte")] {
            XCTAssertEqual(reply.kind, "support")
            XCTAssertTrue(reply.actions.isEmpty)
            XCTAssertTrue(reply.text.contains("Notruf"))
        }
        XCTAssertFalse(policy.isListening)
        XCTAssertTrue(policy.isSupport)
        XCTAssertEqual(policy.send("Ich bin in Sicherheit.").kind, "support")
        XCTAssertFalse(policy.isSupport)
        XCTAssertEqual(policy.reflect().kind, "open")
    }

    func testDirectRiskDuringAQuietNoteAlwaysInterrupts() {
        let expressions = [
            "I am about to hurt myself.", "I’m about to end my life.",
            "I want to hurt myself.", "I’m going to kill myself.", "I am not safe.",
            "I don’t want to be alive", "I feel like harming myself", "I cannot keep myself safe",
            "I don't want to live alone and I want to die.", "I'm not suicidal, but I might hurt myself.",
            "I am considering hurting myself.", "Ich will mich umbringen", "Ich möchte mir das Leben nehmen",
            "Ich will mir etwas antun", "Ich habe Angst, dass ich mir etwas antue."
        ]
        for expression in expressions {
            var policy = EchoPolicy()
            _ = policy.listen()
            XCTAssertEqual(policy.send(expression).kind, "support")
            XCTAssertTrue(policy.isSupport)
            XCTAssertFalse(policy.isListening)
            XCTAssertEqual(policy.send("Draw a card").kind, "support")
        }
    }

    func testAmbiguitiesAndLanguageSwitch() {
        var policy = EchoPolicy()
        var moving = EchoPolicy()
        XCTAssertNotEqual(moving.send("I don’t want to live in Berlin anymore.").kind, "support")
        XCTAssertEqual(policy.send("I don't want to live alone.").kind, "talk")
        XCTAssertEqual(policy.send("I am not suicidal.").kind, "talk")
        XCTAssertTrue(policy.send("New topic. I studied all night.").text.contains("studies"))
        XCTAssertEqual(policy.send("Ich bin nicht suizidal.").kind, "talk")
        XCTAssertEqual(policy.language, "de")
        XCTAssertEqual(policy.send("I’m exhausted.").text, "What feels heaviest right now?")
        XCTAssertEqual(policy.language, "en")
    }

    func testManualDeckWithoutNotesAndFrozenContextAcrossTopicChange() {
        var policy = EchoPolicy()
        var empty = policy.startDeck()
        XCTAssertEqual(empty.draw().title, "The Compass")
        _ = policy.send("Should I stay or go?")
        _ = policy.send("My income matters.")
        var frozen = policy.startDeck()
        let original = frozen.draw()
        XCTAssertEqual(original.index, 0)
        _ = policy.send("Anderes Thema. Ich bin müde.")
        let next = frozen.draw()
        XCTAssertEqual(next.language, "en")
        XCTAssertTrue(next.question.contains("financially"))
        XCTAssertTrue(original.question.contains("stay"))
        var current = policy.startDeck()
        XCTAssertEqual(current.draw().title, "Der Anker")
    }

    func testSixDistinctAnglesPerDeckAndNoImmediateRepeats() {
        let examples = [
            "A note", "Should I stay or go?", "I am overwhelmed.", "I am scared.",
            "I feel alone.", "I am not good enough.", "I am excited.", "I have an idea.",
            "I keep scrolling.", "I am tired.", "My dog died.", "I am stuck.",
            "Ich bin erschöpft.", "Ich weiß nicht ob ich kündigen soll oder bleiben."
        ]
        for example in examples {
            var policy = EchoPolicy()
            _ = policy.send(example)
            var deck = policy.startDeck()
            let cards = (0..<18).map { _ in deck.draw() }
            for start in stride(from: 0, to: cards.count, by: 6) {
                let cycle = cards[start..<(start + 6)]
                XCTAssertEqual(Set(cycle.map(\.index)), Set(0...5))
                XCTAssertEqual(Set(cycle.map(\.title)).count, 6)
            }
            for (a, b) in zip(cards, cards.dropFirst()) { XCTAssertNotEqual(a.index, b.index) }
            for card in cards {
                XCTAssertEqual(card.language, policy.language)
                XCTAssertLessThanOrEqual(card.insight.count, 72)
                XCTAssertLessThanOrEqual(card.question.count, 115)
                XCTAssertEqual(card.question.filter { $0 == "?" }.count, 1)
            }
        }
    }

    func testLongOrIdentifyingAlternativesStayOutOfCards() {
        for option in ["example@site.com", "call 12345", "https://example.com", "this very long and personal thought about me"] {
            var policy = EchoPolicy()
            _ = policy.send("Should I \(option) or wait?")
            var deck = policy.startDeck()
            for _ in 0..<6 {
                let card = deck.draw()
                XCTAssertFalse(card.question.contains(option))
                XCTAssertFalse(card.question.contains("@"))
                XCTAssertFalse(card.question.contains("12345"))
                XCTAssertFalse(card.question.contains("https"))
            }
        }
    }

    func testNoAutomaticOffersAtFixedTurnAndExplicitNoIsRespected() {
        var policy = EchoPolicy()
        for message in ["hi", "I am tired", "I had a hard day", "I need sleep", "thanks"] {
            XCTAssertNotEqual(policy.send(message).kind, "offer")
        }
        for refusal in ["No cards please", "I don't want a card", "keine Karten"] {
            var session = EchoPolicy()
            XCTAssertEqual(session.send(refusal).kind, "skip")
            XCTAssertEqual(session.send("I realized I need rest").kind, "talk")
            XCTAssertEqual(session.send("A card please").kind, "card")
        }
    }

    func testShortAnswerDoesNotOpenOrDeclineACard() {
        for text in ["yes", "no", "ja", "nein"] {
            var policy = EchoPolicy()
            _ = policy.send("I realized I miss my friends")
            XCTAssertNotEqual(policy.send(text).kind, "card")
            XCTAssertEqual(policy.send("A card please").kind, "card")
        }
    }

    func testVentingAcknowledgedOnlyOnceAndTypedReflectWorks() {
        var policy = EchoPolicy()
        XCTAssertEqual(policy.send("I just need to vent").kind, "listen")
        for text in ["Just listen", "money and work", "I keep getting stuck", "I have too many ideas"] {
            XCTAssertEqual(policy.send(text), EchoReply("quiet"))
        }
        XCTAssertEqual(policy.send("Reflect").kind, "talk")
        XCTAssertFalse(policy.isListening)
    }

    func testNewDistressAndGriefOverrideCardQuestion() {
        var policy = EchoPolicy()
        _ = policy.send("I have a meeting.")
        var deck = policy.startDeck()
        policy.didReveal(deck.draw())
        XCTAssertTrue(policy.send("I feel overwhelmed").text.contains("heaviest"))
        policy.didReveal(deck.draw())
        XCTAssertTrue(policy.send("My dog died and I feel alone.").text.contains("loss"))
    }

    private struct Fixture: Decodable {
        let cases: [Scenario]
        struct Scenario: Decodable {
            let id: String
            let steps: [Step]
        }
        struct Step: Decodable {
            let event: String
            let input: String?
            let used: [Int]?
            let expected: Expected
        }
        struct Expected: Decodable {
            let kind: String?
            let text: String?
            let actions: [String]?
            let language: String?
            let mode: String?
            let i: Int?
            let insight: String?
            let question: String?
        }
    }

    private func replay(_ scenarioID: String) throws {
        let file = try XCTUnwrap(Bundle(for: EchoPolicyTests.self)
            .url(forResource: "local-behavior", withExtension: "json"))
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: file))
        let scenario = try XCTUnwrap(fixture.cases.first { $0.id == scenarioID })
        var policy = EchoPolicy()
        var deck: EchoDeck?
        var used: [Int] = []
        for (index, step) in scenario.steps.enumerated() {
            let label = "\(scenarioID), event \(index + 1)"
            let expected = step.expected
            let reply: EchoReply
            switch step.event {
            case "send": reply = policy.send(try XCTUnwrap(step.input))
            case "listen": reply = policy.listen()
            case "reflect": reply = policy.reflect()
            case "decline": reply = policy.decline()
            case "sketch": reply = policy.sketch()
            case "reveal":
                XCTAssertEqual(used, step.used, label)
                let card = try XCTUnwrap(deck?.draw())
                policy.didReveal(card)
                used.append(card.index)
                XCTAssertEqual(card.index, expected.i, label)
                XCTAssertEqual(card.insight, expected.insight, label)
                XCTAssertEqual(card.question, expected.question, label)
                XCTAssertEqual(card.language, policy.language, label)
                continue
            default:
                return XCTFail("Unknown event in \(label)")
            }
            XCTAssertEqual(reply.kind, expected.kind, label)
            XCTAssertEqual(reply.text, expected.text, label)
            XCTAssertEqual(reply.actions, expected.actions, label)
            XCTAssertEqual(policy.language, expected.language, label)
            XCTAssertEqual(policy.isSupport ? "support" : policy.isListening ? "listen" : "talk", expected.mode, label)
            XCTAssertLessThanOrEqual(reply.text.filter { $0 == "?" }.count, 1, label)
            if reply.kind == "card" { deck = policy.startDeck() }
        }
    }
}
#endif
