import AppAuth
import CryptoKit
import Supabase
import UIKit

/// A separate instance owns each screen's authorization. AppAuth does not
/// persist a Google account or silently add profile or previously granted scopes.
@MainActor
final class GoogleSignInFlow {
    enum Failure: Error { case unexpectedPermissions, noPresenter }

    private var session: OIDExternalUserAgentSession?

    static func request() throws -> (request: OIDAuthorizationRequest, nonce: String) {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String,
              id.hasSuffix(".apps.googleusercontent.com"),
              let callback = URL(string: id.split(separator: ".").reversed().joined(separator: ".") + ":/oauth2callback"),
              let nonce = OIDAuthorizationRequest.generateState() else { throw URLError(.badURL) }
        let config = OIDServiceConfiguration(
            authorizationEndpoint: URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!,
            tokenEndpoint: URL(string: "https://oauth2.googleapis.com/token")!
        )
        // AppAuth creates state and PKCE. Google gets the digest, Supabase gets the original.
        let digest = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
        let request = OIDAuthorizationRequest(
            configuration: config, clientId: id, scopes: ["openid", "email"],
            redirectURL: callback, responseType: OIDResponseTypeCode, nonce: digest,
            additionalParameters: ["include_granted_scopes": "false", "access_type": "online"]
        )
        return (request, nonce)
    }

    static func credentials(scope: String?, idToken: String?, accessToken: String?,
                            nonce: String) throws -> OpenIDConnectCredentials {
        // Google can return the canonical userinfo URI for the email scope.
        let granted = (scope ?? "").split(separator: " ").map {
            $0 == "https://www.googleapis.com/auth/userinfo.email" ? "email" : String($0)
        }
        guard Set(granted) == ["openid", "email"] else { throw Failure.unexpectedPermissions }
        guard let idToken, !idToken.isEmpty else { throw URLError(.badServerResponse) }
        // Supabase checks the access token against at_hash when present in the ID token.
        return .init(provider: .google, idToken: idToken, accessToken: accessToken, nonce: nonce)
    }

    func authorize(privateSession: Bool) async throws -> OpenIDConnectCredentials? {
        guard session == nil, !Task.isCancelled else { return nil }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }),
              var presenter = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
            throw Failure.noPresenter
        }
        while let next = presenter.presentedViewController { presenter = next }

        let (request, nonce) = try Self.request()
        defer { session = nil }
        let result: OIDAuthState? = try await withCheckedThrowingContinuation { continuation in
            session = OIDAuthState.authState(byPresenting: request, presenting: presenter,
                                             prefersEphemeralSession: privateSession) { state, error in
                if let error = error as NSError? {
                    if error.domain == OIDGeneralErrorDomain,
                       error.code == OIDErrorCode.userCanceledAuthorizationFlow.rawValue ||
                       error.code == OIDErrorCode.programCanceledAuthorizationFlow.rawValue {
                        continuation.resume(returning: nil)
                    } else {
                        continuation.resume(throwing: error)
                    }
                } else if let state {
                    continuation.resume(returning: state)
                } else {
                    continuation.resume(throwing: URLError(.badServerResponse))
                }
            }
        }
        guard !Task.isCancelled, session != nil, let result else { return nil }
        // AppAuth resolves the effective scope from the token, authorization
        // response or original request, in that order, when Google omits it.
        let tokens = result.lastTokenResponse
        return try Self.credentials(scope: result.scope, idToken: tokens?.idToken,
                                    accessToken: tokens?.accessToken, nonce: nonce)
    }

    func resume(with url: URL) {
        guard url.scheme?.hasPrefix("com.googleusercontent.apps.") == true else { return }
        // AppAuth checks the exact redirect and state against this pending request.
        _ = session?.resumeExternalUserAgentFlow(with: url)
    }

    func cancel() {
        session?.cancel()
        session = nil
    }
}
