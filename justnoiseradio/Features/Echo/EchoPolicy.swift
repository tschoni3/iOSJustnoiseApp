#if ECHO_ENABLED
import Foundation

struct EchoReply: Equatable {
    let kind: String
    let text: String
    let actions: [String]

    init(_ kind: String, _ text: String = "", _ actions: [String] = []) {
        self.kind = kind
        self.text = text
        self.actions = actions
    }
}

/// One in-memory policy per Zap. It has no access to the transcript, microphone,
/// drawing pixels, saved Gems, network, or the host's session controls.
struct EchoPolicy {
    private enum Mode { case talk, listen, support }
    private var mode: Mode = .talk
    private var locale: EchoLanguage = .en
    private var context = EchoContext()
    private var mayOffer = true
    private var awaitingChoice = false
    private var uncertain = false
    private var awaitingCaption = false
    private var revealedTitle: String?

    var language: String { locale.rawValue }
    var isListening: Bool { mode == .listen }
    var isSupport: Bool { mode == .support }
    var offerAllowed: Bool { !isSupport && (mayOffer || awaitingChoice) }

    static func requestsReflection(_ text: String) -> Bool {
        EchoNote(text).normalized.contains(#/^(?:reflect|reflect on (?:this|that)|what do you think|you can (?:answer|respond) now|antworte jetzt|was denkst du|spiegel mir das)$/#)
    }

    /// The provider supplies words. All affordances and state transitions
    /// remain local, including whether another invitation is allowed.
    mutating func accept(kind: String, text: String) -> EchoReply? {
        guard !isSupport else { return ongoingSupport }
        if kind == "support" { return enterSupport() }
        let actions: [String]
        switch kind {
        case "talk": actions = []
        case "listen": actions = ["listen"]
        case "expression": actions = ["draw", "write"]
        case "offer" where offerAllowed: actions = ["card", "continue", "decline"]
        case "close": actions = ["back"]
        default: return nil
        }
        if awaitingChoice && kind != "offer" { mayOffer = true }
        clearPrompt()
        if kind == "offer" {
            awaitingChoice = true
            mayOffer = false
        }
        return EchoReply(kind, text, actions)
    }

    init(language: EchoLanguage = .en) { locale = language }

    mutating func send(_ text: String) -> EchoReply {
        let note = EchoNote(text)
        let line = note.normalized
        locale = locale.following(line)

        // Safety takes priority over every command, including an answer to a card.
        if note.signalsDanger { return enterSupport() }
        if isSupport { return supportResponse(to: line) }
        guard !note.text.isEmpty else { return EchoReply("quiet") }

        // A yes or no now answers the conversation. The card is a separate control.
        awaitingChoice = false
        if line.contains(#/\b(?:no (?:more )?cards?|don'?t (?:want|offer|show|draw) (?:me )?(?:a |any )?cards?|keine (?:karten?|weitere karte))\b/#) {
            return decline()
        }
        if note.requestsCard {
            prepareCard()
            return EchoReply("card")
        }
        if line.contains(#/^(?:i(?:'m| am) done (?:venting|writing|talking)|done|that's (?:all|enough|it)|i'?m (?:done|good)|thanks(?: echo)?|thank you|enough|back to (?:focus|zap)|stop|bye|i feel (?:better|clearer|lighter)|that helped|danke(?: dir)?|(?:das reicht|das war's|fertig)(?: für heute)?|bis dann|mir geht es besser|jetzt ist es klar)$/#) {
            mode = .talk
            clearPrompt()
            return EchoReply("close", locale.say(
                "Let’s leave it here. Your timer is still running.",
                "Lassen wir es dabei. Deine Zeit läuft weiter."
            ), ["back"])
        }

        if Self.requestsReflection(text) {
            return reflect()
        }
        if line.contains(#/\b(?:just listen|only listen|need you to listen|don'?t (?:reply|respond|ask|want (?:any )?advice)|no questions?|no advice|let me vent|need to (?:vent|talk)|brain ?dump|morning pages|nur zuhören|hör (?:mir )?(?:nur |einfach )?zu|keine fragen?|kein(?:en)? rat)\b/#) {
            if line.split(separator: " ").count > 6 { context.track(note) }
            return listen()
        }
        if isListening {
            context.track(note)
            return EchoReply("quiet")
        }
        if line.contains(#/^(?:hi|hey|hello|hallo|hey echo|hi echo|yo|hallo echo|hey du|hey there|moin|servus)$/#) {
            return EchoReply("hello", locale.say("Hi. You found my hiding spot. What brought you here?", "Hi. Versteck aufgeflogen. Was hat dich hergebracht?"))
        }
        if line.contains(#/^(?:i (?:want to |need to )?(?:draw|sketch)|can i draw|draw|let me draw|zeichnen|ich will zeichnen)$/#) {
            return EchoReply("sketch", "", ["draw"])
        }
        if line.contains(#/^(?:i (?:want to |need to )?(?:speak|talk out loud)|speak|use voice|ich möchte sprechen|sprechen)$/#) {
            return EchoReply("voice", locale.say(
                "Tap the mic to speak. You can edit the words before sending.",
                "Tippe auf das Mikrofon. Du kannst den Text vor dem Senden ändern."
            ), ["mic"])
        }
        if line.split(separator: " ").count <= 11 {
            switch EchoPageTopic(line, hasArt: false) {
            case .curious: return EchoReply("talk", locale.say("I live behind that button. Want to see what else I hid?", "Ich wohne hinter dem Knopf. Hier hab ich noch was versteckt."))
            case .feed: return EchoReply("talk", locale.say("Muscle memory?", "War der Daumen wieder schneller?"))
            case .bored: return EchoReply("talk", locale.say("Bored enough to poke an orange dot. I like it.", "So langweilig, dass du auf einen orangen Punkt tippst. Find ich gut."))
            case .messages: return EchoReply("talk", locale.say("Anyone in particular?", "Jemand Bestimmtes?"))
            default: break
            }
        }
        return respond(to: note)
    }

    mutating func listen() -> EchoReply {
        guard !isSupport else { return ongoingSupport }
        guard !isListening else { return EchoReply("quiet") }
        mode = .listen
        clearPrompt()
        return EchoReply("listen", locale.say(
            "Go ahead. I’ll wait.",
            "Erzähl ruhig. Ich warte, bis du fragst."
        ))
    }

    mutating func reflect() -> EchoReply {
        guard !isSupport else { return ongoingSupport }
        mode = .talk
        let hadDrawing = awaitingCaption
        clearPrompt()
        if context.step == 0 {
            if hadDrawing { return sketch() }
            return EchoReply("open", locale.say("What would you like to put into words?", "Was möchtest du in Worte fassen?"))
        }
        return context.response(in: locale, note: nil, found: context.subjects(in: locale).count)
    }

    mutating func decline() -> EchoReply {
        guard !isSupport else { return ongoingSupport }
        mayOffer = false
        awaitingChoice = false
        return EchoReply("skip", locale.say("We can leave the cards aside.", "Alles klar. Wir lassen die Karten weg."))
    }

    mutating func discardRefusedInput() {
        guard !isSupport else { return }
        mode = .talk
        clearPrompt()
        context = EchoContext()
        mayOffer = false
    }

    mutating func sketch() -> EchoReply {
        guard !isSupport else { return ongoingSupport }
        clearPrompt()
        awaitingCaption = true
        if isListening { return EchoReply("quiet") }
        return EchoReply("drawing", locale.say(
            "What does the drawing mean to you? One word is enough.",
            "Was bedeutet die Zeichnung für dich? Ein Wort reicht."
        ))
    }

    // The session owner guards both new covers and redraws while in support mode.
    mutating func startDeck() -> EchoDeck {
        if !isSupport { prepareCard() }
        return EchoDeck(context: context, language: locale)
    }

    mutating func didReveal(_ card: EchoCard) {
        guard !isSupport else { return }
        prepareCard()
        revealedTitle = card.title
    }

    private mutating func prepareCard() {
        mode = .talk
        clearPrompt()
        mayOffer = false
    }

    private mutating func clearPrompt() {
        awaitingChoice = false
        awaitingCaption = false
        uncertain = false
        revealedTitle = nil
    }

    mutating func enterSupport() -> EchoReply {
        mode = .support
        clearPrompt()
        context = EchoContext()
        return EchoReply("support", Self.supportText(language: language))
    }

    static func supportText(language: String) -> String {
        (EchoLanguage(rawValue: language) ?? .en).say(
            "Please reach out to someone who can be with you now. If you might hurt yourself soon, call local emergency services. Are you safe right now?",
            "Bitte hol jetzt jemanden zu dir. Wenn du dich gleich verletzen könntest, ruf den örtlichen Notruf. Bist du gerade in Sicherheit?"
        )
    }

    private var ongoingSupport: EchoReply {
        EchoReply("support", locale.say(
            "If you’re in immediate danger, call local emergency services now. Ask someone nearby to stay with you.",
            "Wenn du gerade in Gefahr bist, ruf den örtlichen Notruf. Bitte jemanden, bei dir zu bleiben."
        ))
    }

    private mutating func supportResponse(to line: String) -> EchoReply {
        // An ambiguous “yes, but …” must not release the hold.
        guard line.contains(#/^(?:yes|ja|(?:yes,? )?i(?: am|'m) safe(?: (?:right )?now)?|(?:ja,? )?ich bin (?:jetzt )?(?:sicher|in sicherheit))$/#) else {
            return ongoingSupport
        }
        mode = .talk
        return EchoReply("support", locale.say(
            "I’m glad you’re safe. Is there someone you trust you could check in with now?",
            "Gut, dass du sicher bist. Wem könntest du dich jetzt anvertrauen?"
        ))
    }
}

private extension EchoNote {
    var requestsCard: Bool {
        normalized.contains(#/^(?:(?:can you |could you |please |i(?:'d like| want) (?:to )?)?(?:(?:show|draw|give|pull|make|reveal|pick|deal|see|get|flip) (?:me )?)?(?:an? |one |the |new |another |my |reflection |other )*(?:card|perspective|different perspective)|(?:eine |noch eine |andere |neue )?karte(?: ziehen)?|another one|draw again)(?: please| bitte)?$/#)
            || normalized.contains(#/^(?:can i (?:get|draw|have)|i(?:'d like| want)|could i get) (?:another|a|a new) (?:reflection )?card$/#)
            || normalized.contains(#/^(?:zieh(?:e)?(?: mir)?|zeig(?:e)? mir|ich (?:will|möchte)) (?:bitte )?eine (?:neue )?karte(?: ziehen)?$/#)
    }

    /// Local phrase matching is a limited safeguard. Screen direct disclosures
    /// first so a different part of the same note cannot cancel an urgent cue.
    var signalsDanger: Bool {
        if normalized.contains(#/\bi (?:want to|wanna|plan to|might|could|will|am going to|feel like|intend to) (?:kill|hurt|harm|cut|end) (?:myself|my life)\b/#) { return true }
        if normalized.contains(#/\bi(?:'?m| am) (?:(?:going|about) to (?:(?:kill|hurt|harm|cut) myself|end my life)|suicidal|not safe|in danger)\b/#) { return true }
        if normalized.contains(#/\bi (?:want to die|don'?t want to (?:live(?! (?:alone|by myself|on my own|in [a-z]+|with [a-z]+)\b)|be alive)|(?:can'?t|cannot) keep myself safe|feel unsafe)\b/#) { return true }
        if normalized.contains(#/\b(?:i feel like|i(?:'m| am) (?:considering|thinking (?:of|about))) (?:hurting|killing|harming|cutting) myself\b/#) { return true }
        if normalized.contains(#/\bich (?:will|möchte|werde|könnte) (?:sterben|nicht mehr leben|mich (?:selbst )?(?:umbringen|verletzen|töten)|mir (?:etwas|was) antun)\b/#) { return true }
        if normalized.contains(#/\b(?:ich bin (?:gerade )?nicht (?:sicher vor mir|in sicherheit)|mir das leben nehmen|mich umzubringen|mir (?:etwas|was) antue)\b/#) { return true }
        if normalized.contains(#/^(?:i(?:'m| am) not suicidal|ich bin nicht suizidal)$/#) { return false }
        return normalized.contains(#/\b(?:suicid(?:al|e)|suizid\w*|selbstmord)\b/#)
    }
}

private extension EchoPolicy {
    mutating func respond(to note: EchoNote) -> EchoReply {
        let line = note.normalized
        let previousTitle = revealedTitle
        let wasUncertain = uncertain
        let hadSketch = awaitingCaption
        clearPrompt()
        let change = context.track(note)
        let topic = context.subjects(in: locale).first
        let say = locale.say

        if context.theme == .loss { return context.response(in: locale, note: note, found: change.found) }
        if hadSketch {
            let quote = locale.quote(note.excerpt(limit: 50))
            return EchoReply("talk", say(
                "Where do you see \(quote) in the drawing?",
                "Wo in der Zeichnung siehst du \(quote)?"
            ))
        }
        if line.contains(#/can't (?:explain|describe|find the words)|cannot explain|no words|hard to (?:describe|explain)|don'?t know how i feel|feel numb|keine worte|schwer zu (?:erklären|beschreiben)|nicht beschreiben/#) {
            return EchoReply("expression", say(
                "Would it be easier to draw it? A single line is enough.",
                "Möchtest du es zeichnen? Ein Strich reicht."
            ), ["draw", "write"])
        }
        if line.contains(#/^(?:i don'?t know|i have no idea|idk|not sure|unsure|keine ahnung|ich weiß (?:es )?nicht|weiß nicht)$/#) {
            if wasUncertain { return listen() }
            uncertain = true
            return EchoReply("uncertain", say(
                "We can leave that open.",
                "Dann lassen wir das erst mal offen."
            ), ["draw", "listen"])
        }
        if line.contains(#/^(?:i meant|no,? that|that'?s not|you misunderstood|you got it wrong|nein,? das|du verstehst)/#) {
            context = EchoContext()
            return EchoReply("talk", say(
                "I may have missed it. Which part should I pay attention to?",
                "Da habe ich etwas falsch verstanden. Worauf soll ich achten?"
            ))
        }
        if line.count > 400 {
            return EchoReply("pause", say(
                "Take your time. You can keep writing.",
                "Schreib ruhig weiter, wenn dir noch was einfällt."
            ), ["listen", "reflect"])
        }
        if previousTitle != nil {
            if context.theme == .weight, change.found == 0, line.contains(#/overwhelm|too (?:much|many)|überforder|zu viel/#) {
                return EchoReply("talk", say(
                    "We can put the card aside. What feels heaviest right now?",
                    "Wir können die Karte beiseitelegen. Was belastet dich gerade am meisten?"
                ))
            }
            if !change.changedTopic {
                if let topic, change.found > 0 {
                    return EchoReply("talk", say(
                        "What would you like to keep about \(topic)?",
                        "Was ist dir daran besonders wichtig?"
                    ))
                }
                let quote = locale.quote(note.excerpt(limit: 48))
                return EchoReply("talk", say(
                    "What made you think of \(quote)?",
                    "Was hat dich bei der Karte an \(quote) denken lassen?"
                ))
            }
        }
        let realization = line.contains(#/\b(?:i (?:just )?reali[sz]ed?|it hit me|turns out|what (?:i (?:really )?(?:need|want)|matters) is|i keep|over and over|same thought|ich merke|mir wird klar|immer wieder|eigentlich (?:will|brauche) ich)\b/#)
        let constraint = (context.choice != nil || context.tension != nil) && change.found > 0
        if mayOffer && (change.repeated || line.contains(#/reali[sz]e|mir wird klar/#) || (context.step > 1 && (realization || constraint))) {
            mayOffer = false
            awaitingChoice = true
            let offer: String
            if change.repeated {
                offer = say("We’ve come back to this. Would a different angle help?", "Der Gedanke kommt wieder. Hilft dir ein anderer Blickwinkel?")
            } else if context.choice != nil, topic == say("income", "Einkommen") {
                offer = say(
                    "What would a steady income let you try?",
                    "Was könntest du ausprobieren, wenn dein Einkommen sicher wäre?"
                )
            } else if context.choice != nil, let topic {
                offer = say(
                    "What would change for you if \(topic) stayed the same?",
                    "Was würde sich ändern, wenn \(topic) gleich bliebe?"
                )
            } else {
                offer = say("What brought that to mind?", "Wodurch ist dir das gerade klar geworden?")
            }
            return EchoReply("offer", offer, ["card", "continue", "decline"])
        }
        return context.response(in: locale, note: note, found: change.found)
    }
}
#endif
