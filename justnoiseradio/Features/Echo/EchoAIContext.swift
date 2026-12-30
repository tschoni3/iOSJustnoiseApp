#if ECHO_ENABLED
import Foundation

/// A positive list of text approved for processing. Never rebuilt from the UI
/// transcript: a draft, pre-consent turn or saved Gem cannot be recovered here.
struct EchoAIContext {
    private(set) var turns: [EchoTurn] = []
    private(set) var quiet: [EchoTurn] = []

    var hasUserText: Bool { turns.contains { $0.role == "user" } }

    /// Keep a note with recognizable identifiers entirely local. Avoid using
    /// the previous topic as a substitute for the withheld note.
    @discardableResult
    mutating func record(_ text: String, role: String = "user", listening: Bool = false) -> Bool {
        guard !text.isEmpty, text.utf16.count <= 3_200,
              !text.contains(#/(?i)@|https?:\/\/|www\.|\b(?:sk-[a-z0-9_-]{10,}|bearer\s+\S+|(?:password|passwort|api[ _-]?key)\b)|\b[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\b|(?:\d[\s()+.-]*){7}/#)
        else {
            if role == "user" { self = EchoAIContext() }
            return false
        }
        let turn = EchoTurn(role: role, text: text)
        if listening { quiet = Self.suffix(quiet + [turn]) }
        else { turns = Self.suffix(turns + [turn]) }
        return true
    }

    mutating func finishListening(includeNotes: Bool) {
        if includeNotes { turns = Self.suffix(turns + quiet) }
        quiet.removeAll()
    }

    /// A deck takes this snapshot when the user requests its cover.
    var snapshot: EchoAIContext {
        var copy = self
        copy.quiet = []
        return copy
    }

    private static func suffix(_ history: [EchoTurn]) -> [EchoTurn] {
        var recent = history.suffix(12)
        var budget = recent.reduce(0) { $0 + $1.text.utf16.count }
        while budget > 14_000 { budget -= recent.removeFirst().text.utf16.count }
        return Array(recent)
    }

    func request(language: String, offer: Bool = false, cardExclusions: [Int]? = nil) -> EchoRequest? {
        var recent = turns[...]
        while recent.contains(where: { $0.role == "user" }) {
            let input = EchoRequest(task: cardExclusions == nil ? "reply" : "card",
                                    lang: language, turns: Array(recent),
                                    allowOffer: cardExclusions == nil && offer,
                                    used: cardExclusions ?? [])
            if let data = try? JSONEncoder().encode(input), data.count <= 48 * 1024 { return input }
            recent.removeFirst()
        }
        return nil
    }
}
#endif
