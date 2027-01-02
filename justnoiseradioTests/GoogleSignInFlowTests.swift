import AppAuth
import CryptoKit
import Supabase
import XCTest
@testable import justnoiseradio

final class GoogleSignInFlowTests: XCTestCase {
    @MainActor
    func testSignInRequestsOnlyIdentityAndEmailOnTheRegisteredIOSCallback() throws {
        let clientID = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String)
        let types = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]])
        let schemes = types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        let (request, nonce) = try GoogleSignInFlow.request()
        let url = request.authorizationRequestURL()
        XCTAssertEqual(url.scheme, "https")
        XCTAssertEqual(url.host, "accounts.google.com")
        let query = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        func value(_ key: String) -> String? { query.first { $0.name == key }?.value }
        XCTAssertEqual(value("client_id"), clientID)
        let scheme = clientID.split(separator: ".").reversed().joined(separator: ".")
        XCTAssertTrue(schemes.contains(scheme))
        XCTAssertEqual(value("redirect_uri"), scheme + ":/oauth2callback")
        XCTAssertEqual(value("response_type"), "code")
        XCTAssertEqual(value("scope"), "openid email")
        XCTAssertEqual(value("include_granted_scopes"), "false")
        XCTAssertEqual(value("access_type"), "online")
        for key in ["scope", "include_granted_scopes", "access_type"] {
            XCTAssertEqual(query.filter { $0.name == key }.count, 1)
        }
        XCTAssertEqual(value("code_challenge_method"), "S256")
        XCTAssertNotNil(value("code_challenge"))
        XCTAssertNotNil(value("state"))
        XCTAssertEqual(value("nonce"), SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined())
        XCTAssertFalse(url.absoluteString.contains("supabase.co"))
        XCTAssertFalse(url.absoluteString.contains(nonce))
        let retry = try GoogleSignInFlow.request()
        XCTAssertNotEqual(retry.nonce, nonce)
        XCTAssertNotEqual(retry.request.state, request.state)
        XCTAssertNotEqual(retry.request.codeChallenge, request.codeChallenge)
    }

    @MainActor
    func testOnlyIdentityAndEmailCanReachTheTokenExchange() throws {
        for scope in ["openid email", "https://www.googleapis.com/auth/userinfo.email openid"] {
            let credentials = try GoogleSignInFlow.credentials(
                scope: scope, idToken: "fixture-id", accessToken: "fixture-access", nonce: "raw-nonce"
            )
            XCTAssertEqual(credentials.provider, .google)
            XCTAssertEqual(credentials.idToken, "fixture-id")
            XCTAssertEqual(credentials.accessToken, "fixture-access")
            XCTAssertEqual(credentials.nonce, "raw-nonce")
        }
        let rejected: [String?] = [
            nil, "", "openid", "email", "openid email profile",
            "openid email https://www.googleapis.com/auth/userinfo.profile",
            "openid https://www.googleapis.com/auth/userinfo.email https://www.googleapis.com/auth/analytics.readonly",
            "openid email https://www.googleapis.com/auth/drive"
        ]
        for scope in rejected {
            XCTAssertThrowsError(try GoogleSignInFlow.credentials(
                scope: scope, idToken: "fixture-id", accessToken: "fixture-access", nonce: "raw-nonce"
            )) { error in
                XCTAssertEqual(error as? GoogleSignInFlow.Failure, .unexpectedPermissions)
            }
        }
        XCTAssertThrowsError(try GoogleSignInFlow.credentials(
            scope: "openid email", idToken: nil, accessToken: "fixture-access", nonce: "raw-nonce"
        ))
    }
}
