import AuthenticationServices
import GoogleSignIn
import Supabase
import SwiftUI

extension String {
    var isValidEmail: Bool {
        let pattern = "[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,64}"
        return NSPredicate(format: "SELF MATCHES %@", pattern).evaluate(with: self)
    }

    var isStrongPassword: Bool { count >= 6 }
}

enum AccountStep: Hashable {
    case connected, signup, login, verify, reset, sent

    static func entry(isInitialSetup: Bool) -> Self {
        isInitialSetup ? .connected : .login
    }

    var isConfirmation: Bool { self == .verify || self == .sent }
}

struct SignInView: View {
    private let isInitialSetup: Bool
    @EnvironmentObject private var manager: SupabaseManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page: AccountStep
    @State private var verifyOrigin: AccountStep = .signup
    @State private var signupOrigin: AccountStep = .connected
    @State private var email = ""
    @State private var password = ""
    @State private var pending = false
    @State private var message: String?
    @State private var sentAgain = false
    @FocusState private var emailFocused: Bool
    @FocusState private var passwordFocused: Bool

    init(isInitialSetup: Bool = false) {
        self.isInitialSetup = isInitialSetup
        _page = State(initialValue: .entry(isInitialSetup: isInitialSetup))
    }

    private var backDestination: AccountStep? {
        switch page {
        case .connected: nil
        case .login: isInitialSetup ? .connected : nil
        case .signup: signupOrigin
        case .verify: verifyOrigin
        case .reset: .login
        case .sent: .reset
        }
    }

    var body: some View {
        let tint = page.isConfirmation || page == .connected ? AccountTone.aqua : AccountTone.iris
        AccountScreen(tint: tint, back: backDestination.map { destination in { move(to: destination) } }) {
            switch page {
            case .connected: connected
            case .login, .signup: credentials
            case .verify, .sent: inbox
            case .reset: reset
            }
        }
        .id(page)
        .transition(.opacity)
        .disabled(pending)
        .overlay { if pending { AccountProgress() } }
        .alert("Try again", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: message ?? "")
        }
        .onOpenURL { url in
            if url.scheme?.hasPrefix("com.googleusercontent.apps.") == true {
                _ = GIDSignIn.sharedInstance.handle(url)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .jnPasswordDidChange)) { _ in
            move(to: .login)
        }
    }

    private var connected: some View {
        Group {
            Spacer(minLength: 18)
            JNOnboardingOrbit(tint: AccountTone.aqua)
                .frame(width: 210, height: 210)
                .overlay {
                    Image(systemName: "checkmark")
                        .font(.system(size: 58, weight: .medium))
                        .foregroundStyle(AccountTone.aqua)
                }
                .accessibilityHidden(true)
                .jnAppear()
            AccountHeading("Zap connected.", body: "Nothing’s blocked yet.\nSign up or log in to finish setup.")
                .padding(.top, 24)
            Spacer(minLength: 28)
            providers.jnAppear(0.32)
            AccountAction("Continue with email") { move(to: .signup) }
                .padding(.top, 12)
            AccountLink("Log in") { move(to: .login) }
                .padding(.top, 8)
            policies.padding(.top, 14)
        }
    }

    @ViewBuilder private var credentials: some View {
        if page == .signup {
            Spacer(minLength: 16)
            AccountEmblem(symbol: "envelope")
            AccountHeading("Create your account", body: "Use your email to sign up.")
                .padding(.top, 30)
            Spacer(minLength: 30)
        } else {
            Spacer(minLength: 16)
            AccountHeading("Log in")
            providers.padding(.top, 32)
            HStack(spacing: 16) {
                Rectangle().fill(.white.opacity(0.20)).frame(height: 1)
                Text("or use email").font(.footnote).foregroundStyle(AccountTone.detail)
                    .fixedSize(horizontal: true, vertical: false)
                Rectangle().fill(.white.opacity(0.20)).frame(height: 1)
            }
            .padding(.vertical, 22)
        }

        credentialFields

        if page == .signup {
            Text("Use at least 6 characters.")
                .font(.footnote)
                .foregroundStyle(AccountTone.detail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
            Spacer(minLength: 26)
            AccountLink("Already have an account? Log in") { move(to: .login) }
            AccountAction("Create account", action: submitCredentials).padding(.top, 14)
        } else {
            AccountLink("Forgot password?") { move(to: .reset) }
                .foregroundStyle(AccountTone.iris)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.top, 4)
            Spacer(minLength: 4)
            AccountLink("New here? Create an account") { move(to: .signup) }
            AccountAction("Log in", action: submitCredentials).padding(.top, 14)
        }
        if !isInitialSetup { policies.padding(.top, 8) }
    }

    private var credentialFields: some View {
        Group {
            AccountField(title: "Email", value: $email, kind: .username, submitLabel: .next,
                         submit: { passwordFocused = true }, focus: $emailFocused)
            AccountField(title: "Password", value: $password,
                         kind: page == .signup ? .newPassword : .password,
                         submit: submitCredentials, focus: $passwordFocused)
                .padding(.top, 20)
        }
    }

    private var reset: some View {
        Group {
            Spacer(minLength: 18)
            AccountEmblem(symbol: "key", size: 90)
            AccountHeading("Forgot your password?", body: "Enter your email and we’ll send you a link to reset it.")
                .padding(.top, 42)
            resetField.padding(.top, 54)
            Spacer(minLength: 32)
            AccountAction("Send reset link", action: requestReset)
        }
    }

    private var resetField: some View {
        AccountField(title: "Email", value: $email, kind: .emailAddress,
                     submit: requestReset, focus: $emailFocused)
    }

    @ViewBuilder private var inbox: some View {
        Spacer(minLength: 36)
        AccountEmblem(symbol: page == .verify ? "envelope" : "paperplane",
                      tint: AccountTone.aqua, size: 110)
        AccountHeading("Check your inbox.").padding(.top, 60)
        if page == .verify {
            VStack(spacing: 6) {
                Text("Open the link we sent to")
                Text(verbatim: email)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .privacySensitive()
                Text("Then come back here to finish.").padding(.top, 6)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(AccountTone.detail)
            .padding(.top, 16)
            Spacer(minLength: 28)
            if sentAgain {
                Text("Email sent. Check your inbox.")
                    .font(.footnote)
                    .foregroundStyle(AccountTone.aqua)
            }
            AccountLink("Resend email") {
                perform {
                    try await manager.client.auth.resend(email: email, type: .signup)
                    sentAgain = true
                }
            }
            AccountAction("I’ve confirmed my email", action: submitCredentials).padding(.top, 14)
        } else {
            Text("If there’s an account with that email, you’ll get a link to reset your password.")
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .foregroundStyle(AccountTone.detail)
                .padding(.top, 18)
            Spacer(minLength: 28)
            AccountLink("Try a different email") { move(to: .reset) }
            AccountAction("Back to login") { move(to: .login) }.padding(.top, 14)
        }
    }

    private var providers: some View {
        VStack(spacing: 12) {
            SignInWithAppleButton(.continue) { request in
                request.requestedScopes = [.email, .fullName]
            } onCompletion: { result in
                perform {
                    guard let credential = try result.get().credential as? ASAuthorizationAppleIDCredential,
                          let token = credential.identityToken,
                          let idToken = String(data: token, encoding: .utf8) else {
                        message = String(localized: "Apple couldn’t sign you in. Please try again.")
                        return
                    }
                    try await manager.client.auth.signInWithIdToken(
                        credentials: .init(provider: .apple, idToken: idToken)
                    )
                }
            }
            .signInWithAppleButtonStyle(.black)
            .frame(height: 56)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.24)).allowsHitTesting(false))

            Button {
                perform { try await GoogleSignInManager.shared.signIn() }
            } label: {
                HStack(spacing: 10) {
                    Image("google_icon").resizable().frame(width: 20, height: 20)
                        .accessibilityHidden(true)
                    Text("Continue with Google")
                        .font(.headline)
                        .multilineTextAlignment(.center)
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Color(white: 0.095), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.15)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var policies: some View {
        HStack(spacing: 12) {
            Link(destination: URL(string: "https://store.justnoise.shop/policies/terms-of-service")!) {
                Text("Terms of Use").underline().frame(minHeight: 44)
            }
            Text("·").accessibilityHidden(true)
            Link(destination: URL(string: "https://store.justnoise.shop/policies/privacy-policy")!) {
                Text("Privacy Policy").underline().frame(minHeight: 44)
            }
        }
        .tint(AccountTone.detail)
        .foregroundStyle(AccountTone.detail)
        .font(.footnote)
    }

    // Only the app's AuthSessionStore advances an authenticated user to Home.
    private func move(to next: AccountStep) {
        emailFocused = false
        passwordFocused = false
        message = nil
        sentAgain = false
        if next == .verify {
            verifyOrigin = page
        } else {
            password = ""
        }
        if next == .signup && page != .verify { signupOrigin = page }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) {
            page = next
        }
    }

    private func validateEmail() -> Bool {
        email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard email.isValidEmail else {
            message = String(localized: "Please enter a valid email address.")
            return false
        }
        return true
    }

    private func requestReset() {
        guard validateEmail() else { return }
        perform {
            try await PasswordRecovery.request(email: email, manager: manager)
            move(to: .sent)
        }
    }

    private func submitCredentials() {
        guard validateEmail() else { return }
        guard !password.isEmpty else {
            message = String(localized: "Please enter your password.")
            return
        }
        if page == .signup && !password.isStrongPassword {
            message = String(localized: "Use at least 6 characters.")
            return
        }
        perform {
            if page == .signup {
                let exists: PostgrestResponse<Bool> = try await manager.client
                    .rpc("check_duplicate_user", params: ["p_email": email])
                    .execute()
                if exists.value {
                    message = String(localized: "An account with this email already exists. Try logging in.")
                    return
                }
                let response = try await manager.client.auth.signUp(email: email, password: password)
                if response.session == nil { move(to: .verify) }
            } else {
                // A confirmation tap must prove the session, even after returning from Mail.
                try await manager.client.auth.signIn(email: email, password: password)
            }
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !pending else { return }
        emailFocused = false
        passwordFocused = false
        pending = true
        message = nil
        sentAgain = false
        Task { @MainActor in
            defer { pending = false }
            do {
                try await action()
            } catch let error as ASAuthorizationError where error.code == .canceled {
                return
            } catch let error as GIDSignInError where error.code == .canceled {
                return
            } catch let error as AuthError where error.errorCode == .emailNotConfirmed && page == .login {
                move(to: .verify)
            } catch let error as AuthError where error.errorCode == .emailNotConfirmed {
                message = String(localized: "Open the link in your email first, then try again.")
            } catch let error as AuthError where error.errorCode == .invalidCredentials {
                if page == .verify { move(to: .login) }
                message = String(localized: "Check your email and password, then try again.")
            } catch let error as AuthError where error.errorCode == .overEmailSendRateLimit || error.errorCode == .overRequestRateLimit {
                message = String(localized: "Please wait a minute before trying again.")
            } catch let error as AuthError where error.errorCode == .weakPassword {
                message = String(localized: "Choose a stronger password and try again.")
            } catch {
                message = String(localized: "Couldn’t finish that request. Check your connection and try again.")
            }
        }
    }
}

// MARK: - Google Sign In Manager
@MainActor
private final class GoogleSignInManager {
    static let shared = GoogleSignInManager()

    func signIn() async throws {
        guard let windowScene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }),
              let presentingVC = windowScene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
            throw NSError(domain: "GoogleSignIn", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "No presenting view controller found."])
        }

        // The app target already supplies its client ID and return scheme via Info.plist.
        guard let id = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String else {
            throw URLError(.badServerResponse)
        }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: id)
        let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presentingVC)
        guard let idToken = result.user.idToken?.tokenString else {
            throw NSError(domain: "GoogleSignIn", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "No idToken found."])
        }

        let accessToken = result.user.accessToken.tokenString
        let nonce = decodeNonce(from: idToken)

        try await SupabaseManager.shared.client.auth.signInWithIdToken(
            credentials: .init(
                provider: .google,
                idToken: idToken,
                accessToken: accessToken,
                nonce: nonce
            )
        )

    }

    private func decodeNonce(from idToken: String) -> String? {
        let segments = idToken.split(separator: ".")
        guard segments.count > 1 else { return nil }
        let payloadSegment = segments[1]
        var base64String = String(payloadSegment)
        let remainder = base64String.count % 4
        if remainder > 0 {
            base64String = base64String.padding(toLength: base64String.count + 4 - remainder, withPad: "=", startingAt: 0)
        }
        guard let data = Data(base64Encoded: base64String),
              let json = try? JSONSerialization.jsonObject(with: data, options: []),
              let dict = json as? [String: Any] else { return nil }
        return dict["nonce"] as? String
    }
}

#Preview("After pairing") {
    SignInView(isInitialSetup: true)
        .environmentObject(SupabaseManager.shared)
}

#Preview("Returning user") {
    SignInView()
        .environmentObject(SupabaseManager.shared)
}
