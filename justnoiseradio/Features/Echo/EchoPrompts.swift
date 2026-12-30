#if ECHO_ENABLED
import Foundation

extension EchoContext {
    /// Reflect uses the current summary without submitting the note a second time.
    func response(in language: EchoLanguage, note: EchoNote?, found: Int) -> EchoReply {
        let say = language.say
        let quote = language.quote
        let topics = subjects(in: language)
        let line = note?.normalized ?? ""
        func talk(_ text: String, _ actions: [String] = []) -> EchoReply {
            EchoReply("talk", text, actions)
        }

        if theme == .loss {
            return talk(step == 1
                ? say("I’m sorry for your loss. You can tell me about them, if you want.", "Das tut mir leid. Wenn du magst, erzähl mir von der Person.")
                : say("We can stay with this memory for a moment.", "Wir können bei dieser Erinnerung bleiben."))
        }
        if line.contains(#/^(?:what should i do|what do i do|how do i start|was (?:mache|soll) ich(?: tun)?|any advice)$/#) {
            return talk(say(
                "If you explained it to a friend, where would you start?",
                "Wo würdest du anfangen, wenn du es einem Freund erzählst?"
            ))
        }
        if let tension, step == 1 {
            let wish = tension.wish
            let need = tension.need
            if need.lowercased().contains(#/\b(?:income|salary|paycheck|einkommen|gehalt)\b/#),
               wish.lowercased().contains(#/\b(?:job|jobs|arbeit|kündigen)\b/#) {
                return talk(say(
                    "What would you need to know about the pay before changing jobs?",
                    "Was müsste beim Gehalt klar sein, bevor du wechselst?"
                ))
            }
            if tension.constraint == "can't afford" {
                return talk("You want to \(wish). What part of the cost feels hardest to work around?")
            }
            if tension.constraint == "have to" {
                return talk("You want to \(wish) and still have to \(need). Which part has some flexibility?")
            }
            return talk(say(
                "You want to \(wish) and still need \(need). What would make both possible?",
                "Du willst \(wish). Was müsste für dich gesichert sein, damit das geht?"
            ))
        }
        if let choice {
            if let topic = topics.first, step.isMultiple(of: 2) {
                return talk(say(
                    "How would each option affect \(topic) on an ordinary day?",
                    "Was würde jede der beiden Möglichkeiten im Alltag für \(topic) bedeuten?"
                ))
            }
            if step == 1 {
                let x = quote(EchoNote(choice.first).excerpt(limit: 45))
                let y = quote(EchoNote(choice.second).excerpt(limit: 45))
                return talk(say(
                    "What would \(y) give you that \(x) doesn’t?",
                    "Was könnte dir \(y) geben, das dir bei \(x) fehlt?"
                ))
            }
            return talk(say("What would you most miss if you let the first option go?", "Was würde dir fehlen, wenn du die erste Möglichkeit loslässt?"))
        }
        if note != nil, leavingJob {
            if line.contains(#/unsicherheit|danach|uncertaint|what happens after/#) {
                return talk(say("Which part of leaving is still up in the air?", "Was ist für dich nach der Kündigung noch offen?"))
            }
            if line.contains(#/\b(?:income|money|rent|einkommen|geld|miete)\b/#) {
                return talk(say("How long could you get by without a paycheck?", "Wie lange kämst du ohne Gehalt hin?"))
            }
            if step == 1 && theme != .fear {
                return talk(say("What’s keeping you in the job?", "Was hält dich noch in dem Job?"))
            }
        }
        if theme == .missing, step == 1 {
            if line.contains(#/\b(?:painting|paint|malen|gemalt)\b/#) {
                let outdoors = line.contains(#/\b(?:garden|outside|outdoors|garten|draußen)\b/#)
                return talk(outdoors
                    ? say("What did you love painting outside?", "Was hast du draußen am liebsten gemalt?")
                    : say("What did you love to paint?", "Was hast du am liebsten gemalt?"))
            }
            if line.contains(#/\b(?:piano|guitar|violin|klavier|gitarre|geige)\b/#) {
                return talk(say("What did you love playing?", "Was hast du am liebsten gespielt?"))
            }
            if line.contains(#/\b(?:friends?|them|him|her|family|parents?|brother|sister|dad|mom|freunde?|freundin|ihn|sie|familie|eltern|bruder|schwester|papa|mama)\b/#) {
                return talk(say("What do you miss doing together?", "Was habt ihr am liebsten zusammen gemacht?"))
            }
            return talk(say("What do you miss most about it?", "Was genau fehlt dir daran?"))
        }
        if theme == .fear, step == 1 {
            if justMissedSomething && line.contains(#/enjoy|fun|like it|spa[ßs]s?|freude|gefallen/#) {
                return talk(say("That would sting, especially when you’ve missed it this much.",
                                "Das wär schade, gerade weil du es so vermisst."))
            }
            if line.contains(#/\b(?:angst (?:vor|um|zu)|dass|afraid (?:of|to)|scared (?:of|to)|worr\w* about|afraid i|scared i)\b/#) {
                return talk(say("How long has that been on your mind?", "Seit wann beschäftigt dich das?"))
            }
        }
        if theme == .joy && line.contains(#/dinner|lunch|abendessen|mittagessen/#) && line.contains(#/with |mit /#) {
            return talk(say("What did you end up talking about?", "Worüber habt ihr euch unterhalten?"))
        }
        if note == nil {
            if topics.count >= 2 {
                return talk(say(
                    "Where do you want to start, \(topics[0]) or \(topics[1])?",
                    "Du hast \(topics[0]) und \(topics[1]) erwähnt. Womit möchtest du anfangen?"
                ))
            }
            if let anchor {
                return talk(say(
                    "\(quote(anchor + ".")) What came to mind as you wrote that?",
                    "\(quote(anchor)) Was ging dir beim Schreiben durch den Kopf?"
                ))
            }
        }
        if theme == .weight, found >= 3 {
            let group = topics.prefix(3).joined(separator: ", ")
            let capitalized = group.prefix(1).uppercased() + group.dropFirst()
            return talk(say(
                "\(capitalized). Which one’s been on your mind most today?",
                "\(group). Was davon beschäftigt dich heute am meisten?"
            ))
        }
        if theme == .weight, found > 1, topics.count >= 2 {
            return talk(say(
                "There’s \(topics[0]), and there’s \(topics[1]). Which feels heavier today?",
                "Du nennst \(topics[0]) und \(topics[1]). Was belastet dich heute mehr?"
            ))
        }
        if theme == .connection, step > 1 {
            return talk(say("What do you miss most about being together?", "Was vermisst du am meisten am Zusammensein?"))
        }
        if step > 2, line.contains(#/income|money|rent|einkommen|geld|miete/#) {
            return talk(say("What would give you a little breathing room this week?", "Was würde dir diese Woche etwas Luft verschaffen?"))
        }
        if step == 2, found == 1, let topic = topics.first, line.count <= 48 {
            if topic == say("rent", "Miete") {
                return talk(say("Is there a particular payment you’re worried about?", "Geht’s um die nächste Miete?"))
            }
            return talk(say("What’s taking up the most space when it comes to \(topic)?", "Was beschäftigt dich bei dem Thema \(topic) am meisten?"))
        }
        if theme == .weight, line.contains(#/too many ideas|zu viele ideen/#) {
            return talk(say("Which idea would you still want to try next week?", "Welche Idee würdest du nächste Woche noch ausprobieren wollen?"))
        }
        if theme == .phone, step == 1, line.contains(#/i keep|immer wieder/#) {
            return talk(say("What do you notice in the moment just before you reach for it?", "Was merkst du im Moment, bevor du danach greifst?"))
        }
        if step <= 2, let prompt = theme.prompt(in: language, first: step == 1) {
            return talk(prompt, theme == .weight && topics.isEmpty && step == 1 ? ["mic", "write"] : [])
        }
        if let topic = topics.first, step <= 2 {
            return talk(say("What part of \(topic) would you like to untangle?", "Was möchtest du beim Thema \(topic) sortieren?"))
        }
        if step.isMultiple(of: 3) {
            return talk(say("We can let that sit for a moment.", "Das können wir einen Moment so stehen lassen."), ["listen"])
        }
        if let anchor, step % 3 == 1 {
            return talk(say(
                "You said \(quote(anchor)). Which part keeps coming back?",
                "Du sagst \(quote(anchor)). Was davon geht dir immer wieder durch den Kopf?"
            ))
        }
        return talk(say("What would you like to be different?", "Was wünschst du dir anders?"))
    }
}

private extension EchoTheme {
    func prompt(in language: EchoLanguage, first: Bool) -> String? {
        let say = language.say
        switch self {
        case .choice:
            return first
                ? say("Which two options are pulling you in different directions?", "Welche zwei Möglichkeiten kommen für dich infrage?")
                : say("What would make one of them easier to live with?", "Was würde dir die Entscheidung leichter machen?")
        case .weight:
            return first
                ? say("What feels heaviest right now?", "Was belastet dich gerade am meisten?")
                : say("Which part could wait until tomorrow?", "Was davon könnte bis morgen warten?")
        case .mirror:
            return first
                ? say("Whose expectations are you measuring yourself against?", "An wessen Erwartungen misst du dich gerade?")
                : say("What would you say to a friend in the same position?", "Was würdest du einem Freund in der gleichen Lage sagen?")
        case .missing:
            return say("Is there a particular day you remember?", "Denkst du an einen bestimmten Tag?")
        case .connection:
            return say("Who would you like to have around today?", "Wen hättest du heute gern bei dir?")
        case .phone:
            return first
                ? say("What usually happens just before you reach for your phone?", "Was passiert kurz bevor du zum Handy greifst?")
                : say("What did you hope to find when you opened it?", "Was hast du dir beim Öffnen erhofft?")
        case .spark:
            return first
                ? say("Which part would you still enjoy if nobody saw it?", "Was würde dir auch Spaß machen, wenn es niemand sähe?")
                : say("What would you be curious to try once?", "Was würdest du gern einmal ausprobieren?")
        case .joy:
            return first
                ? say("What was the best bit?", "Was war das Schönste daran?")
                : say("What made that moment yours?", "Was hat diesen Moment für dich besonders gemacht?")
        case .fear:
            return first
                ? say("What are you most afraid might happen?", "Wovor hast du gerade am meisten Angst?")
                : say("Which part do you already know for sure?", "Was davon weißt du schon sicher?")
        case .rest:
            return first
                ? say("What would real rest look like today?", "Wie würde echte Erholung heute für dich aussehen?")
                : say("When did you last wake up feeling rested?", "Wann bist du zuletzt ausgeschlafen aufgewacht?")
        case .stuck:
            return first
                ? say("Where do you usually get stuck?", "An welcher Stelle kommst du meistens nicht weiter?")
                : say("What happens right before that point?", "Was passiert direkt davor?")
        case .loss, .tension, .open:
            return nil
        }
    }
}
#endif
