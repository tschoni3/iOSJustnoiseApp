#if ECHO_ENABLED
import Foundation

/// Echo follows the writer's language, including when it differs from the app shell.
enum EchoLanguage: String {
    case en, de

    func following(_ note: String) -> Self {
        if note.contains(#/\b(?:kühlschrank\w*|lampe|glühwürmchen|taschenlampe|sonne|mond|katze|kater|hund|leuchtet|sterne|ein|eine|der|das|mein)\b/#) { return .de }
        if note.contains(#/\b(?:fertig|langweilig|langeweile|gelangweilt|neugierig|nichts|wer bist du|was bist du|garten|hey du|moin|servus|reicht|daumen|gewohnheit|öffnen|schauen|reinschauen|wollte|das war's|malen|schreiben)\b/#) { return .de }
        if note.contains(#/\b(?:ich|mich|mir|ist|meine?|oder|keine?|doch|gerade|heute|zwischen|weiß|danke|bitte|zuhören|brauche|karten?|habe|bin|genug|eigentlich|jetzt|suizid\w*|selbstmord|hör|hallo|antworte|zeichnen|sprechen|anderes thema|überfordert|müde|einsam|einkommen|miete|arbeit|familie|angst|sterben|vermisse|kündigen|unsicherheit)\b/#) {
            return .de
        }
        if note.contains(#/\b(?:i(?:'m|'ve|'ll|'d)?|my|me|between|the|is|that|just|thanks|card|help|can|need|feel|listen|what|word|work|and|job|want|suicide|suicidal)\b/#) {
            return .en
        }
        return self
    }

    func say(_ english: String, _ german: String) -> String {
        self == .de ? german : english
    }

    func quote(_ text: String) -> String {
        say("“\(text)”", "„\(text)“")
    }
}

struct EchoNote {
    let text: String
    let normalized: String

    init(_ raw: String) {
        text = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacing(#/[’‘]/#, with: "'")
        normalized = text.lowercased().replacing(#/[.!?…]+$/#, with: "")
    }

    // Only short excerpts can be reflected in the current conversation.
    func excerpt(limit: Int) -> String {
        let line = text.replacing(#/[.!?…]+$/#, with: "").replacing("?", with: "")
        guard line.count > limit else { return line }
        return String(line.prefix(limit)).replacing(#/\s+\S*$/#, with: "") + "…"
    }
}

enum EchoTheme {
    case open, choice, tension, weight, mirror, connection, missing, phone, spark, joy, fear, rest, stuck, loss

    static func detect(_ text: String) -> Self? {
        // Loss takes precedence over loneliness. A new demand can also supersede a choice.
        if text.contains(#/griev|passed away|\bdied\b|bereave|gestorben|trauer|verstorben/#) { return .loss }
        if text.contains(#/overwhelm|too (?:much|many)|stressed|stressful|burnt? out|burnout|exhaust|swamped|overload|zu viel|überforder|erschöpf|belaste/#) { return .weight }
        if text.contains(#/not (?:good|smart|fast|strong) enough|prove|disappoint|fail|worthless|guilt|ashamed|judge|expectation|impost[eo]r|versag|enttäusch|nicht gut genug|beweisen/#) { return .mirror }
        if text.contains(#/\b(?:scared|anxious|worri\w+|afraid|panic|angst|sorgen)\b/#) { return .fear }
        if text.contains(#/\b(?:i miss|i really miss|vermisse|mir fehlt)\b/#) { return .missing }
        if text.contains(#/\b(?:lonely|alone|belong|left out|isolated|einsam|alleine?|dazugehör\w*)\b/#) { return .connection }
        if text.contains(#/scroll|notification|screen time|my phone|mein handy/#) { return .phone }
        if text.contains(#/\b(?:grat(?:eful|itude)|happy|excited|proud|good day|joy|glücklich|dankbar|stolz|freu|freue)\b/#) { return .joy }
        if text.contains(#/decid|decision|choose|choice|torn|between|clarity|confus|klarheit|entschei|zwischen/#) { return .choice }
        if text.contains(#/creativ|ideas?|inspir|post(?:ing)?\b|kreativ|idee/#) { return .spark }
        if text.contains(#/tired|\brest\b|sleep|müde|schlaf/#) { return .rest }
        if text.contains(#/stuck|procrasti|putting .* off|feststeck|nicht weiter/#) { return .stuck }
        return nil
    }
}

struct EchoChoice {
    let first: String
    let second: String

    static func detect(_ text: String) -> Self? {
        // Avoid scanning every potential start of a choice in a long free-form note.
        guard text.contains(#/(?i) (?:and|or|und|oder|vs\.?|versus) /#) else { return nil }
        let patterns = [
            #/(?i)\bob ich (.+?)(?: soll)? oder (.+?)(?: soll)?[.?!]?$/#,
            #/(?i)\b(?:i (?:can'?t decide|don'?t know) (?:if|whether) i (?:should|want to)|should i) (.+?) or (.+)/#,
            #/(?i)\b(?:between|zwischen) (.+?) (?:and|or|und|oder) (.+)/#,
            #/(?i)\b(?:should i|whether to|whether i should|soll ich|entweder|decide if i|decide whether to) (.+?) (?:or|oder) (.+)/#,
            #/(?i)^(.+?) (?:vs\.?|versus|or|oder) (.+)$/#
        ]
        func option(_ input: Substring) -> String {
            let end = input.firstMatch(of: #/(?i)[.!?,;]|\s+(?:but|because|aber|weil)\s+/#)?.range.lowerBound ?? input.endIndex
            return input[..<end].trimmingCharacters(in: .whitespaces)
        }
        for pattern in patterns {
            guard let match = text.firstMatch(of: pattern) else { continue }
            let a = option(match.1)
            let b = option(match.2)
            if (2...64).contains(a.count), (2...64).contains(b.count), a != b {
                return Self(first: a, second: b)
            }
        }
        return nil
    }

    /// Keep a durable card free of long excerpts, addresses, URLs and numbers.
    var forCard: Self? {
        for option in [first, second] {
            if option.count > 28 || option.contains(#/(?i)[@<>\d/]|https?:|www\b/#) { return nil }
        }
        return self
    }
}

struct EchoTension {
    let wish: String
    let need: String
    let constraint: String

    static func detect(_ text: String) -> Self? {
        guard let match = text.firstMatch(of: #/(?i)\b(?:i(?:'d like| want| wish| would love) to|ich (?:will|möchte)) (.{2,80}?)\s*,?\s+(?:but (?:i )?(?:still )?|aber (?:ich )?)(need|have to|can't afford|brauche|muss) (.{2,68})[.?!]?$/#) else {
            return nil
        }
        func clean(_ phrase: Substring) -> String {
            String(phrase).replacing(#/[.,!?]+$/#, with: "").replacing("?", with: "")
        }
        return Self(wish: clean(match.1), need: clean(match.3), constraint: match.2.lowercased())
    }
}

/// A bounded local summary. No turn list or drawings are needed by the rule engine.
struct EchoContext {
    private(set) var theme: EchoTheme = .open
    private(set) var choice: EchoChoice?
    private(set) var tension: EchoTension?
    private(set) var step = 0
    private(set) var anchor: String?
    private(set) var justMissedSomething = false
    private(set) var leavingJob = false
    private var previousNote: Int?
    private var topics: [Int] = []

    private static let subjects: [(Regex<Substring>, String, String)] = [
        (#/\b(?:income|paycheck|salary|einkommen|gehalt)\b/#, "income", "Einkommen"),
        (#/\b(?:rent|miete|mietkosten)\b/#, "rent", "Miete"),
        (#/\b(?:money|finances?|financial|debt|bills?|geld|schulden|finanzen|rechnungen)\b/#, "money", "Geld"),
        (#/\b(?:stability|security|stable|safety|sicherheit|stabilität)\b/#, "security", "Sicherheit"),
        (#/\b(?:freedom|independence|independent|frei|freiheit|unabhängigkeit)\b/#, "freedom", "Freiheit"),
        (#/\b(?:studio|atelier)\b/#, "the studio", "das Studio"),
        (#/\b(?:business|company|startup|venture|firma|unternehmen|selbstständig|selbstständigkeit)\b/#, "the business", "das Unternehmen"),
        (#/\b(?:boss|manager|chef|chefin)\b/#, "your manager", "deine Führungskraft"),
        (#/\b(?:friends?|friendship|freund(?:e|en|in|schaft)?)\b/#, "friendship", "Freundschaft"),
        (#/\b(?:partner|relationship|wife|husband|girlfriend|boyfriend|beziehung|partnerin)\b/#, "your relationship", "deine Beziehung"),
        (#/\b(?:family|kids|child|children|parents?|mom|dad|brother|sister|mother|father|familie|eltern|bruder|mutter|vater|kinder)\b/#, "family", "Familie"),
        (#/\b(?:sleep|insomnia|schlaf|schlafen)\b/#, "sleep", "Schlaf"),
        (#/\b(?:rest|break|pause|ruhe|erholung)\b/#, "rest", "Erholung"),
        (#/\b(?:creative|creativity|creating|design|kreativ|kreativität)\b/#, "creativity", "Kreativität"),
        (#/\b(?:content|posts?|posting|videos?|publish|reels?|posten)\b/#, "sharing your work", "das Veröffentlichen"),
        (#/\b(?:study|studying|studied|exams?|test|college|school|uni|prüfung|schule|studium)\b/#, "your studies", "das Lernen"),
        (#/\b(?:deadlines?|fristen?|frist|abgabe)\b/#, "the deadline", "die Frist"),
        (#/\b(?:phone|scrolling|screen|notifications?|social media|instagram|tiktok|handy|scrollen|telefon)\b/#, "your phone", "das Handy"),
        (#/\b(?:time|zeit)\b/#, "time", "Zeit"),
        (#/\b(?:work|jobs?|career|working|arbeit|beruf|karriere)\b/#, "work", "Arbeit"),
        (#/\b(?:projects?|projekte?)\b/#, "the project", "das Projekt"),
        (#/\b(?:ideas?|ideen?)\b/#, "the idea", "die Idee")
    ]

    func subjects(in language: EchoLanguage) -> [String] {
        topics.map { language.say(Self.subjects[$0].1, Self.subjects[$0].2) }
    }

    struct Change {
        let found: Int
        let repeated: Bool
        let changedTopic: Bool
    }

    @discardableResult
    mutating func track(_ note: EchoNote) -> Change {
        let text = note.normalized
        let pair = EchoChoice.detect(note.text)
        let conflict = EchoTension.detect(note.text)
        let newTheme = EchoTheme.detect(text)
        let found = Self.subjects.indices.filter { text.contains(Self.subjects[$0].0) }
        let unrelated = !found.isEmpty && !topics.isEmpty && !found.contains(where: topics.contains)
            && choice == nil && ![.weight, .loss, .choice].contains(theme) && text.count > 11 && newTheme == nil
        let pivot = text.contains(#/\b(?:unrelated|new topic|something else|change the subject|different topic|anderes thema|themenwechsel|ganz was anderes)\b/#)
            || text.contains(#/^(?:actually,? |no,? |nein,? |eigentlich )?(?:it's|it is|es geht) (?:about|um)\b/#)
        let reset = pivot || unrelated || pair != nil || conflict != nil
        let previousTheme = theme
        let repeated = !text.isEmpty && previousNote == text.hashValue

        if reset { self = Self() }
        justMissedSomething = !reset && theme == .missing
        if text.contains(#/\b(?:quit|leave|leaving|quitting) (?:my |this |the )?job\b|\bjob\b.*\b(?:kündigen|kuendigen)\b|\bich (?:will|möchte) (?:endlich )?(?:kündigen|kuendigen)\b/#) {
            leavingJob = true
        } else if let newTheme, ![.fear, .choice, .tension].contains(newTheme) {
            leavingJob = false
        }
        if let conflict, newTheme != .loss {
            tension = conflict
            theme = .tension
        } else if let pair, newTheme != .loss {
            choice = pair
            theme = .choice
        } else if let newTheme, newTheme != theme,
                  choice == nil || [.weight, .loss, .connection, .missing, .joy, .phone].contains(newTheme) {
            theme = newTheme
            step = 0
            choice = nil
            tension = nil
            if [.loss, .connection, .missing, .joy, .phone].contains(theme) { topics = [] }
        }

        topics = Array((found + topics.filter { !found.contains($0) }).prefix(4))
        previousNote = text.hashValue
        if (7..<96).contains(note.text.count), !note.text.hasSuffix("?"),
           !text.contains(#/^(?:yes|no|maybe|i don't know|idk|ok|ja|nein|weiß nicht)\b/#) {
            anchor = note.excerpt(limit: 65)
        }
        step += 1
        return Change(found: found.count, repeated: repeated, changedTopic: reset || previousTheme != theme)
    }
}
#endif
