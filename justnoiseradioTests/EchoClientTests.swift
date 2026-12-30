#if ECHO_ENABLED
import Foundation
import XCTest
@testable import justnoiseradio

@MainActor
final class EchoClientTests: XCTestCase {
    private let owner = UUID()
    private let turn = EchoTurn(role: "user", text: "Something on my mind")

    private func fixture(_ name: String) throws -> Data {
        let file = try XCTUnwrap(Bundle(for: EchoClientTests.self)
            .url(forResource: name, withExtension: "json", subdirectory: "fixtures"))
        return try Data(contentsOf: file)
    }

    private func request(
        _ task: String = "reply", lang: String = "en", turns: [EchoTurn]? = nil,
        offer: Bool = false, used: [Int] = []
    ) -> EchoRequest {
        EchoRequest(task: task, lang: lang, turns: turns ?? [turn], allowOffer: offer, used: used)
    }

    private func expect(_ failure: EchoFailure, _ client: EchoClient, input: EchoRequest? = nil) async {
        do {
            _ = try await client.send(input ?? request(), accountID: owner)
            XCTFail("Expected Echo to reject the operation")
        } catch {
            XCTAssertEqual(error as? EchoFailure, failure)
        }
    }

    func testBackendFixturesAndExactAuthenticatedRequest() async throws {
        let reply = try JSONDecoder().decode(EchoRequest.self, from: fixture("request-reply"))
        let card = try JSONDecoder().decode(EchoRequest.self, from: fixture("request-card"))
        let replyData = try fixture("reply")
        let cardData = try fixture("card")
        var sent: [URLRequest] = []
        let client = EchoClient(
            owner: { self.owner },
            accessToken: { id in
                XCTAssertEqual(id, self.owner)
                return "example.token"
            },
            transport: { post in
                sent.append(post)
                return (sent.count == 1 ? replyData : cardData, self.response())
            }
        )
        let first = try await client.send(reply, accountID: owner)
        let second = try await client.send(card, accountID: owner)
        XCTAssertEqual(first, .reply(kind: "talk", text: "What would “starting a studio” give you that “keeping my job” doesn’t?"))
        XCTAssertEqual(second, .card(
            index: 0, insight: "Two paths can protect different needs.",
            question: "What would you miss about “keeping my job” if you chose “starting a studio”?"
        ))
        XCTAssertEqual(sent.count, 2)
        for (post, name) in zip(sent, ["request-reply", "request-card"]) {
            XCTAssertEqual(post.url?.absoluteString, "https://swift-5e8ce9b2e6d0.herokuapp.com/echo")
            XCTAssertEqual(post.httpMethod, "POST")
            XCTAssertEqual(post.value(forHTTPHeaderField: "Content-Type"), "application/json")
            XCTAssertEqual(post.value(forHTTPHeaderField: "Authorization"), "Bearer example.token")
            XCTAssertEqual(post.value(forHTTPHeaderField: "Cache-Control"), "no-store")
            XCTAssertEqual(post.value(forHTTPHeaderField: "X-Justnoise-Echo-Style"), "ios-v2")
            XCTAssertFalse(post.httpShouldHandleCookies)
            let body = try XCTUnwrap(post.httpBody)
            let payload = try JSONSerialization.jsonObject(with: body) as? NSDictionary
            let golden = try JSONSerialization.jsonObject(with: fixture(name)) as? NSDictionary
            XCTAssertEqual(payload, golden)
            XCTAssertFalse(String(decoding: body, as: UTF8.self).contains(owner.uuidString))
        }
    }

    func testRequestLimitsAndInvalidEnvelopesFailBeforeAuth() async throws {
        let boundary = EchoTurn(role: "user", text: String(repeating: "😀", count: 1600))
        let four = Array(repeating: boundary, count: 4)
        let valid = four + [EchoTurn(role: "assistant", text: String(repeating: "a", count: 1200))]
        XCTAssertNoThrow(try request(turns: valid).validatedBody())
        XCTAssertNoThrow(try request("card", lang: "de", turns: Array(repeating: turn, count: 12),
                                     used: [5, 1, 0, 3, 4]).validatedBody())
        let badVersion = try JSONDecoder().decode(EchoRequest.self, from: Data(
            #"{"contractVersion":2,"task":"reply","lang":"en","turns":[{"role":"user","text":"ok"}],"allowOffer":false,"used":[]}"#.utf8
        ))
        let escaped = EchoTurn(role: "user", text: "a" + String(repeating: "\u{1}", count: 3199))
        let invalid = [
            badVersion, request("other"), request(lang: "fr"), request(offer: true, used: [1]),
            request("card", offer: true), request("card", used: [0, 0]), request("card", used: [-1]),
            request("card", used: [6]), request("card", used: Array(0...5)),
            request(turns: []), request(turns: Array(repeating: turn, count: 13)),
            request(turns: [EchoTurn(role: "assistant", text: "No user")]),
            request(turns: [turn, EchoTurn(role: "system", text: "Role")]),
            request(turns: [EchoTurn(role: "user", text: " \n ")]),
            request(turns: [EchoTurn(role: "user", text: boundary.text + "a")]),
            request(turns: valid + [turn]), request(turns: Array(repeating: escaped, count: 3))
        ]
        let client = EchoClient(
            owner: { self.owner },
            accessToken: { _ in XCTFail("Unexpected authentication"); return nil },
            transport: { _ in XCTFail("Unexpected transport"); throw EchoFailure.unavailable }
        )
        for input in invalid { await expect(.invalid, client, input: input) }
    }

    func testSupportIsAReplyForEitherTaskAndExplicitRefusalIsTerminal() async throws {
        for (lang, name) in [("en", "support"), ("de", "support-de")] {
            for task in ["reply", "card"] {
                let result = try EchoWire.decode(fixture(name), status: 200, for: request(task, lang: lang))
                guard case .reply("support", let text) = result else { return XCTFail("Expected support") }
                XCTAssertTrue(text.contains(lang == "de" ? "Notruf" : "emergency services"))
            }
        }
        for data in [try fixture("refused"), Data(), Data(repeating: 32, count: 4097)] {
            XCTAssertThrowsError(try EchoWire.decode(data, status: 422, for: request())) {
                XCTAssertEqual($0 as? EchoFailure, .refused)
            }
        }
        let malformed = Data(#"{"contractVersion":1,"kind":"support","text":"unsafe","action":"draw"}"#.utf8)
        XCTAssertThrowsError(try EchoWire.decode(malformed, status: 200, for: request())) {
            XCTAssertEqual($0 as? EchoFailure, .refused)
        }
        XCTAssertThrowsError(try EchoWire.decode(fixture("support-de"), status: 200, for: request(lang: "en"))) {
            XCTAssertEqual($0 as? EchoFailure, .refused)
        }
    }

    func testReplyLimitsKindsSensitiveDetailsAndExactWireTypes() throws {
        func decode(_ kind: String, _ text: String, offer: Bool = false) throws -> EchoResult {
            let data = try JSONSerialization.data(withJSONObject: ["contractVersion": 1, "kind": kind, "text": text])
            return try EchoWire.decode(data, status: 200, for: request(offer: offer))
        }
        for kind in ["talk", "listen", "expression", "offer", "close"] {
            XCTAssertEqual(try decode(kind, "  Hi: \"ok\"  ", offer: true), .reply(kind: kind, text: "Hi: \"ok\""))
        }
        XCTAssertNoThrow(try decode("talk", String(repeating: "😀", count: 112) + "?"))
        XCTAssertThrowsError(try decode("offer", "Card?"))
        for kind in ["listen", "close", "save", "card"] { XCTAssertThrowsError(try decode(kind, "Go?")) }
        for text in [
            "", "  ", "Go? What?", String(repeating: "😀", count: 113), "a\nb", "a\u{202e}b",
            "https://example.invalid", "www.example.invalid", "a@b", "Bearer something", "sk-fake",
            UUID().uuidString, "+1 (234) 567-89", "<a>", "**headline**", "# title", "[go](here)"
        ] {
            XCTAssertThrowsError(try decode("talk", text))
        }
        for bad in [
            #"{"contractVersion":true,"kind":"talk","text":"ok"}"#,
            #"{"contractVersion":1.0,"kind":"talk","text":"ok"}"#,
            #"{"contractVersion":1,"kind":"talk","text":"ok","text":"again"}"#,
            #"{"contractVersion":1,"kind":"talk","text":"ok","action":"save"}"#,
            #"{"contractVersion":1,"kind":"talk","text":"ok",}"#,
            #"{"contractVersion":1,"kind":"talk","text":1}"#,
            #"{"kind":"talk","text":"ok"}"#, "not json", "[]"
        ] {
            XCTAssertThrowsError(try EchoWire.decode(Data(bad.utf8), status: 200, for: request()))
        }
    }

    func testCardLimitsUsedIndicesAndVerbatimUserTurns() throws {
        func decode(_ i: Any, insight: String = "There is a choice.", question: String = "Why?") throws -> EchoResult {
            let data = try JSONSerialization.data(withJSONObject: [
                "contractVersion": 1, "kind": "card", "i": i, "insight": insight, "question": question
            ])
            let user = EchoTurn(role: "user", text: "I am    considering a move")
            return try EchoWire.decode(data, status: 200, for: request("card", turns: [user], used: [1]))
        }
        let insight = String(repeating: "a", count: 72)
        let question = String(repeating: "b", count: 114) + "?"
        XCTAssertNoThrow(try decode(5, insight: insight, question: question))
        XCTAssertThrowsError(try decode(0, insight: insight + "a"))
        XCTAssertThrowsError(try decode(0, question: "a" + question))
        XCTAssertThrowsError(try decode(0, insight: "Why?"))
        XCTAssertThrowsError(try decode(0, insight: "I AM considering a move."))
        for bad in ["?", "Why", "Why? Now?", "Why? More"] { XCTAssertThrowsError(try decode(0, question: bad)) }
        for bad in [-1, 1, 6, 0.1, "2", false] as [Any] { XCTAssertThrowsError(try decode(bad)) }
        XCTAssertThrowsError(try EchoWire.decode(fixture("card"), status: 200, for: request()))
        XCTAssertThrowsError(try EchoWire.decode(fixture("reply"), status: 200, for: request("card")))
    }

    func testStatusAndCodeMustAgreeAndNeverRetry() async throws {
        let cases: [(Int, String, EchoFailure)] = [
            (400, "invalid_request", .invalid), (400, "secure_transport_required", .invalid),
            (401, "unauthorized", .unauthorized), (413, "too_large", .invalid),
            (415, "unsupported_media_type", .invalid), (422, "refused", .refused),
            (429, "rate_limited", .rateLimited), (502, "invalid_response", .invalid),
            (503, "unavailable", .unavailable), (504, "timeout", .timeout),
            (504, "unauthorized", .invalid), (429, "unknown", .invalid)
        ]
        for (status, code, result) in cases {
            let data = status == 401 ? try fixture("error") : Data(#"{"contractVersion":1,"code":"\#(code)"}"#.utf8)
            var calls = 0
            let client = EchoClient(owner: { self.owner }, accessToken: { _ in "example" }, transport: { _ in
                calls += 1
                return (data, self.response(status))
            })
            await expect(result, client)
            XCTAssertEqual(calls, 1)
        }
    }

    func testNetworkErrorsAreSanitizedWithoutRetries() async {
        let cases: [(URLError.Code, EchoFailure)] = [(.timedOut, .timeout), (.notConnectedToInternet, .unavailable)]
        for (error, failure) in cases {
            var calls = 0
            let client = EchoClient(owner: { self.owner }, accessToken: { _ in "example" }, transport: { _ in
                calls += 1
                throw URLError(error)
            })
            await expect(failure, client)
            XCTAssertEqual(calls, 1)
        }
    }

    func testNoSendWithWrongAccountMissingOrInvalidTokenOrIdentityChange() async {
        for token in [nil, "", "invalid\r\nheader", "has space", "account-switched"] as [String?] {
            var current = owner
            let client = EchoClient(owner: { current }, accessToken: { _ in
                if token == "account-switched" { current = UUID() }
                return token
            }, transport: { _ in XCTFail("Never send"); throw EchoFailure.invalid })
            await expect(.unauthorized, client)
        }
        let mismatch = EchoClient(owner: { nil }, accessToken: { _ in XCTFail("Never refresh"); return nil },
                                  transport: { _ in XCTFail("Never send"); throw EchoFailure.invalid })
        await expect(.unauthorized, mismatch)
        var current = owner
        let changed = EchoClient(owner: { current }, accessToken: { _ in "example" }, transport: { _ in
            current = UUID()
            return (try self.fixture("reply"), self.response())
        })
        await expect(.unauthorized, changed)
    }

    func testSingleDeadlineIncludesAuthAndDiscardsAnUncooperativeLateRefresh() async {
        var pending: CheckedContinuation<String?, Never>?
        let client = EchoClient(owner: { self.owner }, accessToken: { _ in
            await withCheckedContinuation { pending = $0 }
        }, transport: { _ in XCTFail("Late token started a POST"); throw EchoFailure.invalid },
        timeout: .milliseconds(80))
        await expect(.timeout, client)
        pending?.resume(returning: "late")
        await Task.yield()
    }

    func testCancellationDuringAuthOrTransportDoesNotCompleteWithContentOrRetry() async throws {
        for duringAuth in [true, false] {
            let started = expectation(description: "Operation pending")
            var sent = 0
            let client = EchoClient(owner: { self.owner }, accessToken: { _ in
                if duringAuth {
                    started.fulfill()
                    try? await Task.sleep(for: .seconds(5))
                }
                return "example"
            }, transport: { _ in
                sent += 1
                started.fulfill()
                try? await Task.sleep(for: .seconds(5))
                return (try self.fixture("reply"), self.response())
            })
            let work = Task { try await client.send(request(), accountID: owner) }
            await fulfillment(of: [started], timeout: 1)
            work.cancel()
            do {
                _ = try await work.value
                XCTFail("Cancelled operation returned content")
            } catch is CancellationError {}
            XCTAssertEqual(sent, duringAuth ? 0 : 1)
        }
    }

    func testEphemeralSessionRejectsRedirectsWrongMIMEWrongHostAndOversizeReplies() async throws {
        let config = EchoHTTP.configuration()
        XCTAssertNil(config.urlCredentialStorage)
        XCTAssertNil(config.urlCache)
        XCTAssertNil(config.httpCookieStorage)
        XCTAssertFalse(config.httpShouldSetCookies)
        XCTAssertFalse(config.waitsForConnectivity)
        XCTAssertEqual(config.timeoutIntervalForResource, 10.2)
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let other = try XCTUnwrap(URL(string: "https://example.invalid/echo"))
        let neverStarted = session.dataTask(with: EchoHTTP.endpoint)
        var rejected = false
        EchoHTTP.NoRedirect().urlSession(session, task: neverStarted, willPerformHTTPRedirection: response(307),
                                        newRequest: URLRequest(url: other)) { next in rejected = next == nil }
        XCTAssertTrue(rejected)

        let data = try fixture("reply")
        for pair in [(data, response(mime: "text/html")), (data, response(url: other)),
                     (data + Data(repeating: 32, count: 4096), response())] {
            let client = EchoClient(owner: { self.owner }, accessToken: { _ in "example" }, transport: { _ in pair })
            await expect(.invalid, client)
        }
    }

    private func response(
        _ status: Int = 200, mime: String = "application/json; charset=utf-8", url: URL = EchoHTTP.endpoint
    ) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": mime])!
    }
}
#endif
