#if ECHO_ENABLED
/// Each cover owns a frozen, sanitized snapshot. Redrawing does not read the
/// conversation again or mutate a previously revealed card.
struct EchoDeck {
    private enum Angle: Int, CaseIterable {
        case crossroads = 0, mirror, anchor, spark, weight, compass

        func title(in language: EchoLanguage) -> String {
            switch self {
            case .crossroads: return language.say("The Crossroads", "Die Kreuzung")
            case .mirror: return language.say("The Mirror", "Der Spiegel")
            case .anchor: return language.say("The Anchor", "Der Anker")
            case .spark: return language.say("The Spark", "Der Funke")
            case .weight: return language.say("The Weight", "Die Last")
            case .compass: return language.say("The Compass", "Der Kompass")
            }
        }
    }

    private let theme: EchoTheme
    private let language: EchoLanguage
    private let topics: [String]
    private let choice: EchoChoice?
    private var used: [Angle] = []
    var pageTopic: EchoPageTopic?

    var languageCode: String { language.rawValue }
    var exclusions: [Int] {
        if used.count == Angle.allCases.count, let last = used.last { return [last.rawValue] }
        return used.map(\.rawValue)
    }

    mutating func accept(index: Int, insight: String, question: String) -> EchoCard? {
        guard let angle = Angle(rawValue: index), !exclusions.contains(index) else { return nil }
        if used.count == Angle.allCases.count { used.removeAll(keepingCapacity: true) }
        used.append(angle)
        let title = (used.count == 1 ? pageTopic?.design?.title(language) : nil)
            ?? pageTopic?.card(index, in: language).title ?? angle.title(in: language)
        return EchoCard(index: index, language: language.rawValue, title: title,
                        insight: insight, question: question)
    }

    init(context: EchoContext, language: EchoLanguage) {
        self.theme = context.theme
        self.language = language
        self.topics = context.subjects(in: language)
        self.choice = context.choice?.forCard
    }

    private var first: Angle {
        switch theme {
        case .choice: return .crossroads
        case .mirror: return .mirror
        case .connection, .missing, .rest, .fear, .loss, .phone: return .anchor
        case .joy, .spark: return .spark
        case .weight: return .weight
        case .stuck, .tension, .open: return .compass
        }
    }

    mutating func draw() -> EchoCard {
        // Avoid an immediate repeat across cycles without spending a card in the next cycle.
        let last = used.last
        if used.count == Angle.allCases.count { used.removeAll(keepingCapacity: true) }
        if let pageTopic {
            let count = Angle.allCases.count
            let index = last.map { ($0.rawValue + 1) % count } ?? pageTopic.firstIndex
            // A live reveal may already have used some indices before a local fallback.
            for offset in 0..<count {
                let angle = Angle.allCases[(index + offset) % count]
                guard !used.contains(angle), angle != last else { continue }
                used.append(angle)
                return pageTopic.card(angle.rawValue, in: language)
            }
        }
        let order: [Angle] = [first, .compass, .mirror, .anchor, .weight, .spark, .crossroads]
        let angle = order.first { $0 != last && !used.contains($0) } ?? first
        used.append(angle)
        let copy = content(for: angle)
        return EchoCard(
            index: angle.rawValue, language: language.rawValue, title: angle.title(in: language),
            insight: copy.insight, question: copy.question
        )
    }

    private typealias Content = (insight: String, question: String)

    private func card(_ insight: String, _ question: String, _ einsicht: String, _ frage: String) -> Content {
        (language.say(insight, einsicht), language.say(question, frage))
    }

    private func content(for angle: Angle) -> Content {
        if theme == .choice { return choiceContent(for: angle) }
        let subject = topics.first ?? language.say("this thought", "diesen Gedanken")
        if angle == first {
            switch theme {
            case .tension:
                return card(
                    "A change can start with one thing you keep.",
                    subject == "income" ? "How much certainty about your income would make a first step feel possible?" : "What would need to stay steady for you to try a small change?",
                    "Veränderung kann mit etwas beginnen, das bleibt.",
                    "Was muss stabil bleiben, damit du einen Schritt wagen kannst?"
                )
            case .weight:
                let insight = language.say("Some of the weight can wait.", "Manche Last darf warten.")
                if topics.count >= 2 {
                    return (insight, language.say(
                        "Between \(subject) and \(topics[1]), what could wait a day?",
                        "Bei welchem Thema ist mehr Zeit, \(subject) oder \(topics[1])?"
                    ))
                }
                if !topics.isEmpty {
                    return (insight, language.say(
                        "Which part of \(subject) could wait until tomorrow?",
                        "Was kann beim Thema \(subject) bis morgen warten?"
                    ))
                }
                return (insight, language.say("What could you leave until tomorrow?", "Was könntest du bis morgen liegen lassen?"))
            case .missing:
                return card(
                    "Sometimes you miss a particular moment.", "Which day would you like to go back to for a minute?",
                    "Manchmal fehlt einem ein ganz bestimmter Moment.", "An welchen Tag würdest du gern kurz zurück?"
                )
            case .phone:
                return card(
                    "The reach starts before the tap.", "What were you looking for just before you picked up your phone?",
                    "Der Griff beginnt vor dem Tippen.", "Was hast du gesucht, bevor du zum Handy gegriffen hast?"
                )
            case .connection:
                return card(
                    "Belonging can feel like an ordinary evening.", "Who lets you be quiet without having to explain yourself?",
                    "Nähe kann ein ganz normaler Abend sein.", "Bei wem darfst du schweigen, ohne dich zu erklären?"
                )
            case .joy:
                return card(
                    "Small details bring a good moment back.", "Which sound, face or place would you keep?",
                    "Kleine Dinge holen schöne Momente zurück.", "Welchen Klang, welches Gesicht oder welchen Ort willst du behalten?"
                )
            case .spark:
                return card(
                    "Curiosity can be enough for a first draft.", "What part of \(subject) would you try just for fun?",
                    "Neugier reicht für einen ersten Entwurf.", "Was würdest du einfach aus Spaß ausprobieren?"
                )
            case .fear:
                return card(
                    "Some worries come and go.", "When did this last feel a little easier?",
                    "Manchmal ist die Sorge für eine Weile weg.", "Wann war es damit zuletzt etwas leichter?"
                )
            case .rest:
                return card(
                    "Rest can have a place before the work is done.", "What would give you a real break for ten minutes?",
                    "Erholung darf vor Feierabend beginnen.", "Wie sähe eine echte Pause für zehn Minuten aus?"
                )
            case .mirror:
                return card(
                    "A single result can feel like a verdict.", "Whose standard are you using when you think about \(subject)?",
                    "Ein Ergebnis kann sich wie ein Urteil anfühlen.", "An wessen Maßstab misst du dich hier?"
                )
            case .loss:
                return card(
                    "A memory can be small and still matter.", "What little detail would you like to hold on to?",
                    "Auch eine kleine Erinnerung zählt.", "Welches kleine Detail möchtest du behalten?"
                )
            case .open, .stuck, .choice:
                break
            }
        }
        switch angle {
        case .crossroads:
            return card(
                "Two things can matter at once.",
                topics.count > 1 ? "Where do \(subject) and \(topics[1]) compete for your time?" : "What do you want to keep, and what could change?",
                "Mehreres kann gleichzeitig wichtig sein.", "Was soll bleiben, was darf sich ändern?"
            )
        case .mirror:
            return card(
                "A familiar thought can sound like a rule.", "Which expectation about \(subject) would you question for a friend?",
                "Ein vertrauter Gedanke kann wie eine Regel klingen.", "Was würdest du für einen Freund hinterfragen?"
            )
        case .anchor:
            return card(
                "A moment is easier to see than a pattern.", "When did you last feel at ease with \(subject)?",
                "Ein Moment ist greifbarer als ein Muster.", "Wann war es damit zuletzt leicht?"
            )
        case .spark:
            return card(
                "There is room to be curious.", "What would you like to find out about \(subject)?",
                "Neugier darf Platz haben.", "Was würdest du dazu gerne herausfinden?"
            )
        case .weight:
            return card(
                "Some things can wait.", "What would feel different about \(subject) if you had more time?",
                "Manches kann warten.", "Was würde sich ändern, wenn du mehr Zeit hättest?"
            )
        case .compass:
            return card(
                "Attention can point to what matters.",
                topics.isEmpty ? "What keeps asking for your attention today?" : "What do you most want to protect when it comes to \(subject)?",
                "Aufmerksamkeit kann zeigen, was dir wichtig ist.",
                topics.isEmpty ? "Was braucht heute deine Aufmerksamkeit?" : "Was möchtest du beim Thema \(subject) bewahren?"
            )
        }
    }

    private func choiceContent(for angle: Angle) -> Content {
        let x = language.quote(choice?.first ?? "")
        let y = language.quote(choice?.second ?? "")
        switch angle {
        case .crossroads:
            return card(
                "Two paths can protect different needs.",
                choice == nil ? "Which need does each path protect?" : "What would you miss about \(x) if you chose \(y)?",
                "Zwei Wege können zwei Bedürfnisse schützen.",
                choice == nil ? "Welches Bedürfnis steckt hinter jedem Weg?" : "Was würde dir an \(x) fehlen, wenn du \(y) wählst?"
            )
        case .mirror:
            return card(
                "Someone else’s approval can tip the scales.",
                choice == nil ? "Whose opinion are you weighing?" : "If no one knew, would you still choose \(y)?",
                "Anerkennung kann eine Entscheidung beeinflussen.",
                choice == nil ? "Wessen Urteil wiegt hier schwer?" : "Würdest du dich auch ohne Publikum für \(y) entscheiden?"
            )
        case .anchor:
            return card(
                "A normal Tuesday can tell you a lot.",
                choice == nil ? "Which life would you want on a slow day?" : "What would an ordinary morning look like with \(x)?",
                "Ein normaler Dienstag sagt viel aus.",
                choice == nil ? "Welchen Alltag wünschst du dir?" : "Wie sähe ein gewöhnlicher Morgen mit \(x) aus?"
            )
        case .spark:
            return card(
                "A small trial can make a choice clearer.",
                choice == nil ? "What could you try without committing?" : "How could you try \(y) for one afternoon?",
                "Ein kleiner Versuch kann Klarheit bringen.",
                choice == nil ? "Was könntest du unverbindlich testen?" : "Wie könntest du \(y) für einen Nachmittag ausprobieren?"
            )
        case .weight:
            return card(
                "Each path asks something of you.",
                choice == nil ? "Which cost feels manageable?" : "What would you have to give up for \(x)?",
                "Jeder Weg hat seinen Preis.",
                choice == nil ? "Welchen Preis würdest du tragen?" : "Worauf müsstest du für \(x) verzichten?"
            )
        case .compass:
            let question: String
            if let topic = topics.first {
                question = language.say(
                    ["income", "money", "rent", "security"].contains(topic)
                        ? "What would feel financially safe enough to try something new?"
                        : "Which path leaves more room for \(topic)?",
                    "Bei welchem Weg bekommt das Thema \(topic) genug Platz?"
                )
            } else {
                question = language.say("What must stay true on either path?", "Was muss auf beiden Wegen bleiben?")
            }
            return (language.say("One priority can narrow the choice.", "Eine Priorität kann die Wahl erleichtern."), question)
        }
    }
}
#endif
