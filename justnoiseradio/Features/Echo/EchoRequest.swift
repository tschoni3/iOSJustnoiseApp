#if ECHO_ENABLED
import Foundation

struct EchoTurn: Codable, Equatable, Sendable {
    let role: String
    let text: String
}

/// This is the entire outbound JSON shape. The account and token belong to transport.
struct EchoRequest: Codable, Equatable, Sendable {
    let contractVersion: Int
    let task: String
    let lang: String
    let turns: [EchoTurn]
    let allowOffer: Bool
    let used: [Int]

    init(task: String, lang: String, turns: [EchoTurn], allowOffer: Bool, used: [Int]) {
        contractVersion = 1
        self.task = task
        self.lang = lang
        self.turns = turns
        self.allowOffer = allowOffer
        self.used = used
    }

    func validatedBody() throws -> Data {
        guard contractVersion == 1, lang == "en" || lang == "de",
              (task == "reply" && used.isEmpty) || (task == "card" && !allowOffer),
              used.count <= 5, Set(used).count == used.count, used.allSatisfy((0...5).contains),
              (1...12).contains(turns.count), turns.contains(where: { $0.role == "user" }) else {
            throw EchoFailure.invalid
        }
        var remaining = 14_000 // Mobile suffix limit, below the service's 16,000.
        for turn in turns {
            let size = turn.text.utf16.count
            guard turn.role == "user" || turn.role == "assistant", size <= 3_200, size <= remaining,
                  !turn.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw EchoFailure.invalid
            }
            remaining -= size
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        guard let body = try? encoder.encode(self), body.count <= 48 * 1024 else { throw EchoFailure.invalid }
        return body
    }
}

enum EchoResult: Equatable, Sendable {
    case reply(kind: String, text: String)
    case card(index: Int, insight: String, question: String)
}

enum EchoFailure: Error, Equatable, Sendable {
    case refused, unauthorized, rateLimited, timeout, invalid, unavailable
}

enum EchoWire {
    // Even escaped UTF-16 at the maximum reply length fits comfortably.
    static let responseLimit = 4096

    static func decode(_ data: Data, status: Int, for request: EchoRequest) throws -> EchoResult {
        guard data.count <= responseLimit,
              let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw status == 422 ? EchoFailure.refused : EchoFailure.invalid
        }
        let kind = fields["kind"] as? String
        // A malformed refusal or support indication must never permit ordinary generation.
        let invalid: EchoFailure = status == 422 || kind == "support" || fields["code"] as? String == "refused"
            ? .refused : .invalid
        guard exactFlatObject(data, count: fields.count), fields["contractVersion"] as? Int == 1 else {
            throw invalid
        }
        let keys = Set(fields.keys)
        if status != 200 {
            guard keys == ["contractVersion", "code"], let code = fields["code"] as? String else {
                throw invalid
            }
            switch (status, code) {
            case (401, "unauthorized"): throw EchoFailure.unauthorized
            case (422, "refused"): throw EchoFailure.refused
            case (429, "rate_limited"): throw EchoFailure.rateLimited
            case (503, "unavailable"): throw EchoFailure.unavailable
            case (504, "timeout"): throw EchoFailure.timeout
            case (400, "invalid_request"), (400, "secure_transport_required"), (413, "too_large"),
                 (415, "unsupported_media_type"), (502, "invalid_response"): throw EchoFailure.invalid
            default: throw invalid
            }
        }
        if kind == "card" {
            guard keys == ["contractVersion", "kind", "i", "insight", "question"],
                  request.task == "card", let index = fields["i"] as? Int,
                  (0...5).contains(index), !request.used.contains(index),
                  let insight = plain(fields["insight"], limit: 72), !insight.utf8.contains(63),
                  let question = plain(fields["question"], limit: 115),
                  question.utf8.count > 1, question.utf8.last == 63, !question.utf8.dropLast().contains(63) else {
                throw invalid
            }
            let card = normalized(insight + " " + question)
            for turn in request.turns where turn.role == "user" && turn.text.utf16.count >= 22 {
                if card.contains(normalized(turn.text)) { throw invalid }
            }
            return .card(index: index, insight: insight, question: question)
        }
        guard keys == ["contractVersion", "kind", "text"], let kind,
              kind == "support" || request.task == "reply",
              ["talk", "listen", "expression", "offer", "close", "support"].contains(kind),
              kind != "offer" || request.allowOffer,
              let text = plain(fields["text"], limit: 225),
              kind != "support" || text == EchoPolicy.supportText(language: request.lang),
              text.utf8.filter({ $0 == 63 }).count <= (kind == "close" || kind == "listen" ? 0 : 1) else {
            throw invalid
        }
        return .reply(kind: kind, text: text)
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // Keep this exclusion list aligned with the v1 service's plain-text filter.
    private static let privateOrFormatted = try! NSRegularExpression(
        pattern: #"[<>{}@\x00-\x1f\x7f\x60]|https?:|www\.|\b(?:sk-|bearer\s+)|"#
            + #"(?:\d[ ().+-]*){7}|\b[\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12}\b|"#
            + #"\[[^\]]*\]\(|\*\*|^\s*#|[\u200b-\u200f\u202a-\u202e\u2066-\u2069]"#,
        options: .caseInsensitive
    )

    private static func plain(_ raw: Any?, limit: Int) -> String? {
        guard let text = raw as? String, text.utf16.count <= limit,
              privateOrFormatted.firstMatch(in: text, range: NSRange(location: 0, length: text.utf16.count)) == nil else {
            return nil
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Foundation checks JSON syntax but can collapse duplicate keys, accept trailing commas
    /// and bridge booleans or floats to Int. V1 responses are flat strings and integers only.
    private static func exactFlatObject(_ data: Data, count: Int) -> Bool {
        var quoted = false
        var escaped = false
        var fields = 0
        var afterComma = false
        for byte in data {
            if quoted {
                if escaped { escaped = false }
                else if byte == 92 { escaped = true }
                else if byte == 34 { quoted = false }
                continue
            }
            switch byte {
            case 34: quoted = true
            case 58: fields += 1
            case 9, 10, 13, 32: continue
            case 125 where afterComma: return false
            case 123, 125, 44, 45, 48...57: break
            default: return false
            }
            afterComma = byte == 44
        }
        return fields == count
    }
}
#endif
