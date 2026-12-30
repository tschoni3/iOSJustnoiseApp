#if ECHO_ENABLED
import Foundation

/// A one-turn invitation is scoped to the exact text that the writer submitted.
/// Typing more, opening the notebook or stopping the mic never calls the service.
struct EchoGuidance {
    let page: String
    let eligible: Bool
    let isDiscovery: Bool
    private let clearMoment: Bool

    init(page: String, latest: String, mayOffer: Bool) {
        self.page = page
        let line = EchoNote(latest).normalized
        let words = line.split(separator: " ").count
        let asksForPerspective = line.contains(#/ander(?:e[nr]?|em) (?:blickwinkel|perspektive)|perspektivwechsel|anderen blick|different (?:angle|perspective)|fresh perspective|another way to look/#)
        let realization = line.contains(#/\b(?:mir wird klar|mir ist (?:gerade )?klar|ich (?:merke|verstehe) (?:gerade|jetzt)|eigentlich (?:will|brauche) ich|i (?:just )?reali[sz]ed?|it hit me|what i (?:really )?(?:need|want) is)\b/#)
        let divided = line.contains(#/\b(?:ich (?:würde|will|möchte|wollte|wünsch|stehe)|ich hätte gern|i (?:want|wish|would|hope)|i'd (?:love|like))\b/#)
            && line.contains(#/\b(?:aber|doch|gleichzeitig|but|except|at the same time)\b/#)
        let choice = EchoChoice.detect(line) != nil
        let topic = EchoPageTopic(latest, hasArt: false)
        isDiscovery = topic == .feed || topic == .bored || topic == .messages || topic == .curious
        let smallMoment = topic == .joy || topic == .rest
            || (topic == .job && line.contains(#/\b(?:quit|kündigen|kuendigen|jobwechsel)\b/#))
        let dilemma = choice || (divided && (topic == .job || topic == .money || topic == .people))
        clearMoment = isDiscovery || smallMoment || asksForPerspective || (words >= 6 && (realization || dilemma))
        let refrain = line.contains(#/\b(?:keine (?:frage\w*|karten?|tipps)|nur zuhören|no (?:more )?(?:cards?|questions?|advice)|just listen|don't ask|lass mich|du verstehst|you misunderstood)\b/#)
        let uncertain = line.contains(#/^(?:ich weiß (?:es )?nicht|ich bin (?:mir )?unsicher|keine ahnung|i don't know|i am not sure|i'm not sure|not sure)$/#)
        eligible = mayOffer && !refrain && !uncertain && (words >= 4 || asksForPerspective || isDiscovery || smallMoment)
    }

    /// The provider owns semantic offers. A concrete two-sided decision or
    /// realization also gets a card when the reply is an ordinary reflection.
    func invites(after kind: String) -> Bool {
        eligible && (kind == "offer" || (kind == "talk" && clearMoment))
    }
}
#endif
