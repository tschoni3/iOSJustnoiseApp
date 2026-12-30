#if ECHO_ENABLED
import Foundation
import NaturalLanguage

/// Event identity is separate from the six reusable artwork indices in EchoCard.
struct EchoEvent: Equatable {
    enum Kind { case play, draw, social, pause }
    let art: EchoDiscovery
    let type: Kind
    let wash: UInt32
    let title: String
    let front: String
    let back: String

    static let all: [EchoEvent] = [
        .init(art: .orbit, type: .play, wash: 0xd3ece5, title: "Night Shift",
              front: "The moon just quit. Who’s taking the night shift?",
              back: "You pick. I’ll write the ending."),
        .init(art: .frame, type: .draw, wash: 0xf9e3be, title: "Sky Doodle",
              front: "Something’s missing from this sky. Draw it in.",
              back: "That sky’s yours now."),
        .init(art: .fork, type: .social, wash: 0xf9dbcc, title: "First Hello",
              front: "Next time you pass someone you know, say hi first.",
              back: "A tiny two-finger wave counts."),
        .init(art: .letter, type: .social, wash: 0xe7def5, title: "Out Loud",
              front: "That nice thing you almost said to someone? Tell them next time.",
              back: "The more specific, the better. Even if it’s about their socks."),
        .init(art: .garden, type: .pause, wash: 0xdfebd5, title: "Color Hunt",
              front: "Look around. Can you spot three green things?",
              back: "Now close your eyes. Can you name all three?"),
        .init(art: .kite, type: .pause, wash: 0xdceaf8, title: "A Little Air",
              front: "Let your shoulders drop as you breathe out.",
              back: "Your ears and shoulders could use some time apart."),
        .init(art: .orbit, type: .pause, wash: 0xd3ece5, title: "Cold Call",
              front: "Your fridge left a voicemail. What did it say?",
              back: "“Can we talk about that jar from 2019?”"),
        .init(art: .frame, type: .draw, wash: 0xf9e3be, title: "One Line",
              front: "Draw a flying dragon without lifting your finger.",
              back: "Cleared for takeoff. Mind the laundry."),
        .init(art: .letter, type: .social, wash: 0xe7def5, title: "Small Thanks",
              front: "Thank someone for a little thing they do all the time.",
              back: "“You always save me the corner piece.”"),
        .init(art: .garden, type: .pause, wash: 0xdfebd5, title: "Sound Check",
              front: "Listen for three sounds, from near to far.",
              back: "Which one had you tuned out until now?"),
        .init(art: .letter, type: .play, wash: 0xe7def5, title: "Shoe Tunes",
              front: "Your shoes get a theme song. What’s the title?",
              back: "You name it. I’ll cue the band."),
        .init(art: .fork, type: .pause, wash: 0xf9dbcc, title: "The Scenic Route",
              front: "Take a different way back today.",
              back: "Even the other side of the street counts."),
        .init(art: .frame, type: .pause, wash: 0xf9e3be, title: "Tiny Museum",
              front: "Give the nearest object a museum label.",
              back: "“Unclaimed mug. Artist unknown. Circa Monday.”"),
        .init(art: .letter, type: .social, wash: 0xe7def5, title: "Local Lingo",
              front: "Ask a friend for a word only their family uses.",
              back: "Try guessing what it means before they tell you."),
        .init(art: .orbit, type: .play, wash: 0xd3ece5, title: "Open Late",
              front: "A firefly opens a tiny shop. What does it sell?",
              back: "You stock the shelf. I’ll open the doors."),
        .init(art: .kite, type: .pause, wash: 0xdceaf8, title: "Undercover",
              front: "Glance over your shoulder like a spy in a movie.",
              back: "It’s just the kettle. Act natural."),
        .init(art: .orbit, type: .pause, wash: 0xd3ece5, title: "Three Words",
              front: "Make a tiny poem with rain, socks and Jupiter.",
              back: "“Rain again. My socks have moved to Jupiter.”"),
        .init(art: .frame, type: .draw, wash: 0xf9e3be, title: "Cloud Walker",
              front: "Draw a cloud taking its pet for a walk.",
              back: "That’s the whole weather forecast for today."),
        .init(art: .fork, type: .social, wash: 0xf9dbcc, title: "Secret Signal",
              front: "Invent a secret handshake with a friend.",
              back: "The bit where you both mess up stays in."),
        .init(art: .kite, type: .play, wash: 0xdceaf8, title: "Cat for Mayor",
              front: "A cat is running for mayor. What’s the slogan?",
              back: "You write the sign. I’ll count the votes.")
    ]

    static func named(_ title: String) -> Self? { all.first { $0.title == title } }
    var prompt: String { front + " " + back }

    func language(for pick: String, hint: String) -> EchoLanguage {
        let detected = NLLanguageRecognizer.dominantLanguage(for: pick)
        let base: EchoLanguage = detected == .german ? .de : detected == .english ? .en :
            (EchoLanguage(rawValue: hint) ?? .en)
        return base.following(EchoNote(pick).normalized)
    }

    /// The play request has a single approved contribution and the public card.
    /// No conversation history, saved text, reaction or drawing is eligible.
    func request(pick: String, language: EchoLanguage) -> EchoRequest? {
        guard type == .play, !pick.isEmpty else { return nil }
        let action = language.say(
            "Play along. Add one funny ending in English under 90 characters about my pick. No question or advice.",
            "Spiel mit. Ergänze eine witzige Pointe auf Deutsch unter 90 Zeichen zu meiner Idee. Keine Frage, kein Rat.")
        return EchoRequest(task: "reply", lang: language.rawValue, turns: [
            EchoTurn(role: "assistant", text: prompt),
            EchoTurn(role: "user", text: pick + "\n\n" + action)
        ], allowOffer: false, used: [])
    }

    func localEnding(_ input: String, language: EchoLanguage) -> String {
        let note = EchoNote(input).normalized
        let first = input.utf8.reduce(0) { $0 + Int($1) }.isMultiple(of: 2)
        switch title {
        case "Shoe Tunes":
            return first ? language.say("The left shoe comes in a beat early.", "Der linke Schuh setzt zu früh ein.")
                : language.say("The socks sing backup.", "Die Socken singen im Chor.")
        case "Open Late":
            return first ? language.say("A moth buys the whole shelf.", "Eine Motte kauft das ganze Regal.")
                : language.say("The first customer pays with a drop of dew.", "Die erste Kundin zahlt mit einem Tautropfen.")
        case "Cat for Mayor":
            return first ? language.say("A landslide. City Hall is now a cardboard box.", "Gewonnen. Das Rathaus ist jetzt ein Karton.")
                : language.say("The mice demand a recount.", "Die Mäuse fordern eine Neuauszählung.")
        default:
            if note.contains(#/fridge|refrigerator|kühlschrank/#) {
                return language.say("The door shuts. Instant new moon.", "Tür zu. Zack, Neumond.")
            }
            if note.contains(#/dis[ck]okugel|disco.?ball/#) {
                return language.say("Saturn wants to know if you do weddings.", "Saturn fragt, ob du auch auf Hochzeiten auflegst.")
            }
            if note.contains(#/gl.hw.rm|gluehwuerm|firefl|glow.?worm/#) {
                return language.say("One look at the sky and it calls 800 cousins.", "Ein Blick in den Himmel und es ruft 800 Cousins an.")
            }
            if note.contains(#/katze|kater|\bcat\b|kitten/#) {
                return language.say("By midnight, three stars are under the sofa.", "Um Mitternacht liegen schon drei Sterne unterm Sofa.")
            }
            return first ? language.say("The tides would like a word.", "Die Gezeiten hätten da noch eine Frage.")
                : language.say("The key to the sky is under the cloud.", "Der Schlüssel zum Himmel liegt unter der Wolke.")
        }
    }
}

extension EchoRequest {
    var isEventPlay: Bool {
        task == "reply" && !allowOffer && turns.count == 2 && turns.last?.role == "user" &&
            EchoEvent.all.contains { $0.type == .play && turns.first == EchoTurn(role: "assistant", text: $0.prompt) }
    }
}

extension EchoCard {
    var event: EchoEvent? {
        guard let event = EchoEvent.named(title), event.front == insight else { return nil }
        return event
    }
}
#endif
