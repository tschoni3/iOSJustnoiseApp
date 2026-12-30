#if ECHO_ENABLED
import Foundation

/// Local prompt selection uses the page on this device. These cases are
/// never included in an EchoRequest or written to the Gem file.
enum EchoPageTopic {
    case ride, job, money, making, rest, people, choice, joy, sketch, open, feed, bored, messages, curious

    init(_ text: String, hasArt: Bool) {
        let line = EchoNote(text).normalized
        if line.contains(#/fahrrad|radtour|sonntagsrunde|radfahr|cycli|bik(?:e|ing)|riverside/#) { self = .ride }
        else if line.contains(#/miete|geld|gehalt|einkommen|salary|money|savings|\brent\b|paycheck/#) { self = .money }
        else if line.contains(#/job|arbeit|kündig|kuendig|beruf|boss|chef|career|quit|leaving work/#) { self = .job }
        else if line.contains(#/malen|gemalt|malerei|gitarre|töpfer|musik|zeichnen|kreativ|ideen|painting|drawing|pottery|music|creativ|guitar|studio/#) { self = .making }
        else if line.contains(#/stress|müde|überforder|zu viel|kopf voll|viel im kopf|tired|overwhelm|exhaust|sleep|schlaf|ruhe|erschöpf|ausgelaugt/#) { self = .rest }
        else if line.contains(#/\b(?:whatsapp|imessage|messages|nachrichten?|sms|texting|facetime|anrufen|text (?:him|her|my))\b/#) { self = .messages }
        else if line.contains(#/freund|famil|streit|beziehung|gespräch|liebe|bruder|partner|friend|argument|miss her|miss him|love|relationship/#) { self = .people }
        else if line.contains(#/\b(?:insta(?:gram)?|tiktok|tik tok|reels?|snapchat|youtube|reddit|twitter|facebook|threads|social media|(?:doom)?scroll\w*|autopilot|muscle memory|gewohnheit)\b|^x$/#) { self = .feed }
        else if line.contains(#/\b(?:who are you|what is this|what's this|wer bist du|was bist du|was ist das|curious|neugierig)\b/#) { self = .curious }
        else if line.contains(#/\b(?:bored|boredom|gelangweilt|langweilig|langeweile|zeit vertreiben|procrastinating)\b|^(?:warten|nichts|nothing)$/#) { self = .bored }
        else if line.contains(#/\boder\b|zwischen|entscheid|choose|decid|between| or /#) { self = .choice }
        else if line.contains(#/freu|glück|dankbar|gelacht|happy|joy|grateful|glad|garten|garden|blume|sunset|sonnenuntergang|pfannkuchen/#) { self = .joy }
        else { self = hasArt ? .sketch : .open }
    }

    var firstIndex: Int {
        switch self {
        case .job, .choice: 0
        case .feed, .open: 1
        case .money, .joy: 2
        case .making, .bored, .curious: 3
        case .people, .sketch, .messages: 4
        case .rest: 5
        case .ride: 5
        }
    }

    /// The original six illustration IDs stay compatible with previously saved Gems.
    func card(_ index: Int, in language: EchoLanguage) -> EchoCard {
        if index == firstIndex, let design { return design.card(language) }
        let say = language.say
        let title: String
        let copy: (String, String)
        switch index {
        case 0:
            title = say("The Crossroads", "Die Weggabelung")
            copy = self == .job
                ? (say("Imagine your income was secure for a year.", "Stell dir vor, dein Einkommen wäre für ein Jahr sicher."),
                   say("Would you still want the same job?", "Würdest du dann noch denselben Job wollen?"))
                : (say("Two ordinary days, one for each choice.", "Stell dir für jeden Weg einen ganz normalen Tag vor."),
                   say("Which morning would you rather wake up to?", "An welchem Morgen würdest du lieber aufwachen?"))
        case 1:
            title = say("The Seed", "Der Samen")
            copy = self == .joy
                ? (say("A small piece of today can come with you.", "Eine Kleinigkeit von heute darf bleiben."),
                   say("Which moment would you put in your pocket?", "Welchen Moment würdest du einstecken?"))
                : (say("Some things are easier to notice in the quiet.", "Manches fällt erst auf, wenn es still wird."),
                   say("What small thing would you like more of?", "Von welcher Kleinigkeit hättest du gern mehr?"))
        case 2:
            title = say("The Anchor", "Der Anker")
            switch self {
            case .money:
                copy = (say("For a moment, the next three months are covered.", "Stell dir vor, für die nächsten drei Monate wäre gesorgt."),
                        say("Which decision suddenly feels easier?", "Welche Entscheidung fällt dir plötzlich leichter?"))
            case .rest:
                copy = (say("An hour opens up in your calendar.", "In deinem Kalender wird eine Stunde frei."),
                        say("What would you leave it empty for?", "Wofür würdest du sie frei halten?"))
            default:
                copy = (say("Picture a day when you felt at home.", "Denk an einen Tag, an dem du dich zu Hause gefühlt hast."),
                        say("What was there that you could bring into today?", "Was von damals hätte heute Platz?"))
            }
        case 3:
            title = say("The Spark", "Der Funke")
            copy = (say("Imagine nobody gets to see the result.", "Stell dir vor, niemand sieht das Ergebnis."),
                    say("What would you make just for the fun of it?", "Was würdest du einfach aus Spaß machen?"))
        case 4:
            title = say("The Window", "Das Fenster")
            switch self {
            case .people:
                copy = (say("You can write one sentence without having to send it.", "Du darfst einen Satz schreiben, der nie ankommen muss."),
                        say("What would you say?", "Was würdest du sagen?"))
            case .sketch:
                copy = (say("A line can hold a whole story.", "Ein Strich kann eine ganze Geschichte erzählen."),
                        say("If this sketch could speak, what would it say?", "Wenn die Zeichnung sprechen könnte, was würde sie sagen?"))
            default:
                copy = (say("Look at this moment from across the street.", "Schau von der anderen Straßenseite auf diesen Moment."),
                        say("What would you notice from there?", "Was würde dir von dort auffallen?"))
            }
        default:
            title = say("The Compass", "Der Kompass")
            copy = self == .ride
                ? (say("Picture your favourite stretch of road.", "Stell dir deinen Lieblingsabschnitt der Strecke vor."),
                   say("Where would you stop if you had the whole day?", "Wo würdest du anhalten, wenn du den ganzen Tag Zeit hättest?"))
                : (say("For a moment, you have a whole afternoon to yourself.", "Du hast einen Nachmittag ganz für dich."),
                   say("Where would you go first?", "Wohin würdest du zuerst gehen?"))
        }
        return EchoCard(index: index, language: language.rawValue, title: title, insight: copy.0, question: copy.1)
    }

    var design: EchoDiscovery? {
        switch self {
        case .feed: .frame
        case .bored, .curious: .kite
        case .job: .fork
        case .messages: .letter
        case .rest: .orbit
        case .joy: .garden
        default: nil
        }
    }
}

/// Artwork belongs to the iOS page. The live deck still owns its six indices
/// and supplies both lines of copy. Keep old saved questions byte-for-byte.
enum EchoDiscovery: Int, CaseIterable {
    case fork, frame, garden, kite, letter, orbit

    var asset: String {
        switch self {
        case .frame: "EchoFrame"
        case .kite: "EchoKite"
        case .fork: "EchoFork"
        case .letter: "EchoLetter"
        case .orbit: "EchoOrbit"
        case .garden: "EchoGarden"
        }
    }

    func title(_ language: EchoLanguage) -> String {
        switch self {
        case .frame: language.say("The Unposted", "Ungepostet")
        case .kite: language.say("The Loose End", "Fünf Minuten frei")
        case .fork: language.say("The Crossroads", "Die Weggabelung")
        case .letter: language.say("The Postcard", "Die Postkarte")
        case .orbit: language.say("The Quiet Planet", "Der stille Planet")
        case .garden: language.say("The Little Things", "Die kleinen Dinge")
        }
    }

    func card(_ language: EchoLanguage) -> EchoCard {
        let question: String
        switch self {
        case .frame:
            question = language.say("What would you photograph right now if you couldn’t post it?", "Was würdest du gerade fotografieren, nur für dich?")
        case .kite:
            question = language.say("If the next five minutes belonged to your ten-year-old self, what would you do?", "Was hättest du mit zehn Jahren in diesen fünf Minuten gemacht?")
        case .fork:
            question = language.say("If your pay were covered for a year, would you still want the same job?", "Wenn dein Einkommen für ein Jahr sicher wäre, würdest du noch denselben Job wollen?")
        case .letter:
            question = language.say("Who would you send a picture of this exact moment to?", "Wem würdest du ein Bild von genau diesem Moment schicken?")
        case .orbit:
            question = language.say("What shape would the noise in your head take on paper?", "Wenn du das Durcheinander im Kopf zeichnest, welche Form hat es?")
        case .garden:
            question = language.say("Which tiny detail of today would you like to find here a year from now?", "An welche Kleinigkeit von heute würdest du dich in einem Jahr gern erinnern?")
        }
        return EchoCard(index: rawValue, language: language.rawValue, title: title(language), insight: "", question: question)
    }
}
#endif
