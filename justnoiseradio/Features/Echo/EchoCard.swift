import Foundation

/// A snapshot of the exact face the reader saw. Never regenerate saved copy.
struct EchoCard: Codable, Equatable, Hashable, Sendable {
    let index: Int
    let language: String
    let title: String
    let insight: String
    let question: String
    var sketch: EchoSketch? = nil
    var reaction: EchoReaction? = nil
}

/// Optional for all pre-deck Gems. Only an explicit save writes these fields.
struct EchoReaction: Codable, Equatable, Hashable, Sendable {
    let words: String
    let ending: String
    let mark: String?
    let flipped: Bool
}
