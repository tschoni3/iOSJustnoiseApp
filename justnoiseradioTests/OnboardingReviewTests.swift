#if JN_FIRST_SESSION_REVIEW
import Foundation
import Supabase
import SwiftUI
import XCTest
@testable import justnoiseradio

/// Respond locally to password and ID token grants. No external requests or device credentials.
private final class ReviewLoginFixture: URLProtocol {
    static let id = UUID()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url, url.path.hasSuffix("/auth/v1/token"),
              request.httpMethod == "POST", url.query == "grant_type=password" || url.query == "grant_type=id_token" else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Type": "application/json"])!
        let json = """
        {"access_token":"fixture","refresh_token":"fixture","token_type":"bearer",
         "expires_in":3600,"expires_at":\(Date().timeIntervalSince1970 + 3600),
         "user":{"id":"\(Self.id.uuidString)","aud":"authenticated",
         "created_at":"2026-01-01T10:00:00Z","updated_at":"2026-01-01T10:00:00Z"}}
        """
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class OnboardingReviewTests: XCTestCase {
    @MainActor
    func testGoogleReplayKeepsTheOriginalAccountAndRejectsLateTokens() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ReviewLoginFixture.self]
        let login = ReviewLogin(owner: ReviewLoginFixture.id, configuration: configuration)
        let original = SupabaseManager.shared.client.auth
        let savedOwner = original.currentSession?.user.id
        let credentials = try GoogleSignInFlow.credentials(
            scope: "openid email", idToken: "fixture-id", accessToken: "fixture-access", nonce: "fixture-nonce"
        )
        try await login.exchangeGoogleIDToken(credentials)
        XCTAssertEqual(login.auth.currentSession?.user.id, ReviewLoginFixture.id)
        XCTAssertEqual(original.currentSession?.user.id, savedOwner)
        login.close()
        try await login.exchangeGoogleIDToken(credentials)
        XCTAssertNil(login.auth.currentSession)
        XCTAssertEqual(original.currentSession?.user.id, savedOwner)
    }

    func testCredentialsAreScopedToOneReviewAndLateWritesAreIgnored() throws {
        let first = ReviewAuthStorage()
        let other = ReviewAuthStorage()
        let keys = [ReviewAuthStorage.key, ReviewAuthStorage.key + "-code-verifier"]
        for key in keys {
            try first.store(key: key, value: Data([1]))
            XCTAssertNil(try other.retrieve(key: key))
            XCTAssertEqual(try first.retrieve(key: key), Data([1]))
        }
        first.discard()
        for key in keys {
            try first.store(key: key, value: Data([2]))
            XCTAssertNil(try first.retrieve(key: key))
        }
    }

    @MainActor
    func testOnlyFreshSignInForTheOwnerCanAdvanceOnce() {
        let owner = AuthenticatedAccount(id: UUID(), email: nil)
        let login = ReviewLogin(owner: owner.id)
        for kind in [AuthSessionEvent.Kind.initialSession, .passwordRecovery, .tokenRefreshed, .signedOut] {
            XCTAssertEqual(login.receive(.init(kind: kind, account: owner)), .ignore)
        }
        XCTAssertEqual(login.receive(.init(kind: .signedIn, account: nil)), .ignore)
        XCTAssertEqual(login.receive(.init(kind: .signedIn, account: .init(id: UUID(), email: nil))), .mismatch)
        XCTAssertFalse(login.closed)
        XCTAssertEqual(login.receive(.init(kind: .signedIn, account: owner)), .proceed)
        XCTAssertTrue(login.closed)
        XCTAssertEqual(login.receive(.init(kind: .signedIn, account: owner)), .ignore)
    }

    @MainActor
    func testClosingReviewIgnoresDelayedSignIn() {
        let owner = AuthenticatedAccount(id: UUID(), email: nil)
        let login = ReviewLogin(owner: owner.id)
        login.close()
        XCTAssertEqual(login.receive(.init(kind: .signedIn, account: owner)), .ignore)
    }

    @MainActor
    func testPasswordGrantReachesOnlyTemporaryClientAndIsClearedOnExit() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ReviewLoginFixture.self]
        let login = ReviewLogin(owner: ReviewLoginFixture.id, configuration: configuration)
        let original = SupabaseManager.shared.client.auth
        let savedOwner = original.currentSession?.user.id
        XCTAssertFalse(original === login.auth)
        XCTAssertNil(login.auth.currentSession)
        var events = AuthSessionEventSource.live(auth: login.auth).events.makeAsyncIterator()
        let initial = await events.next()
        XCTAssertEqual(initial?.kind, .initialSession)
        XCTAssertNil(initial?.account)
        _ = try await login.auth.signIn(email: "review@example.invalid", password: "example")
        let signedIn = await events.next()
        XCTAssertEqual(signedIn?.kind, .signedIn)
        XCTAssertEqual(login.auth.currentSession?.user.id, ReviewLoginFixture.id)
        XCTAssertEqual(login.receive(try XCTUnwrap(signedIn)), .proceed)
        XCTAssertNil(login.auth.currentSession)
        XCTAssertEqual(original.currentSession?.user.id, savedOwner)
    }

    @MainActor
    func testReviewAccountScreen() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let login = ReviewLogin(owner: UUID())
        let view = NavigationStack {
            SignInView(isInitialSetup: true)
                .environmentObject(SupabaseManager.shared)
                .environment(\.onboardingReviewLogin, login)
        }
        let controller = UIHostingController(rootView: view)
        window.rootViewController = controller
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil; login.close() }
        try await Task.sleep(for: .seconds(1.6))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(bounds: controller.view.bounds, format: format).image { _ in
            XCTAssertTrue(controller.view.drawHierarchy(in: controller.view.bounds, afterScreenUpdates: true))
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = "onboarding-review-login"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
