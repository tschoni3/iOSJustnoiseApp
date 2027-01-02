import AuthenticationServices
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
    @State private var googleSignIn = GoogleSignInFlow()
    #if JN_FIRST_SESSION_REVIEW
    @Environment(\.onboardingReviewLogin) private var reviewLogin
    private var isReview: Bool { reviewLogin != nil }
    private var loginClient: AuthClient { reviewLogin?.auth ?? manager.client.auth }
    private var googleFlow: GoogleSignInFlow { reviewLogin?.googleSignIn ?? googleSignIn }
    #else
    private let isReview = false
    private var loginClient: AuthClient { manager.client.auth }
    private var googleFlow: GoogleSignInFlow { googleSignIn }
    #endif
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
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

    #if DEBUG
    init(previewingSignupFrom origin: AccountStep) {
        self.isInitialSetup = origin == .connected
        _page = State(initialValue: .signup)
        _signupOrigin = State(initialValue: origin)
    }
    #endif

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
        let isForm = page == .login || page == .signup
        let tint = isForm || page.isConfirmation || page == .connected ? AccountTone.aqua : AccountTone.iris
        ScrollViewReader { scroll in
            AccountScreen(tint: tint, back: backDestination.map { destination in { move(to: destination) } },
                          credentials: isForm, welcome: page == .connected) {
                switch page {
                case .connected: connected
                case .login, .signup: credentials
                case .verify, .sent: inbox
                case .reset: reset
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { oldHeight, height in
                // iOS only scrolls the caret into view. Keep the whole control above the keyboard.
                guard isForm, height < oldHeight, emailFocused || passwordFocused else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                    if height >= 254 && typeSize <= .large {
                        scroll.scrollTo(FormAnchor.submit, anchor: .bottom)
                    } else {
                        scroll.scrollTo(FormAnchor.fields, anchor: UnitPoint(x: 0.5, y: 0.38))
                    }
                }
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
        .onOpenURL { url in googleFlow.resume(with: url) }
        .onDisappear { googleFlow.cancel() }
        .onReceive(NotificationCenter.default.publisher(for: .jnPasswordDidChange)) { _ in
            move(to: .login)
        }
    }

    private var connected: some View {
        Group {
            Spacer(minLength: 18)
            AccountHeading("Welcome to Justnoise")
                .lineLimit(typeSize <= .large ? 1 : nil)
                .padding(.bottom, 20)
            providers.jnAppear(0.32)
            AccountAction("Continue with email") { move(to: isReview ? .login : .signup) }
                .padding(.top, 12)
            if !isReview {
                AccountLink("Log in") { move(to: .login) }
                    .padding(.top, 8)
                    .jnAppear(0.44)
            }
            policies.padding(.top, 14).jnAppear(0.44)
        }
    }

    private enum FormAnchor { case fields, submit }

    @ViewBuilder private var credentials: some View {
        let signup = page == .signup
        Spacer(minLength: 8)
        Text(signup ? "Create your account" : "Welcome back")
            .font(.title.bold())
            .tracking(-0.9)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 16).frame(maxHeight: 30)

        if !signup {
            providers
            Spacer(minLength: 10).frame(maxHeight: 20)
            HStack(spacing: 14) {
                Rectangle().fill(.white.opacity(0.16)).frame(height: 1)
                Text("or use email").font(.footnote).foregroundStyle(AccountTone.detail)
                    .layoutPriority(1)
                Rectangle().fill(.white.opacity(0.16)).frame(height: 1)
            }
            Spacer(minLength: 10).frame(maxHeight: 20)
        }

        VStack(spacing: 12) {
            AccountField(title: "Email", value: $email, kind: .username, submitLabel: .next,
                         submit: { passwordFocused = true }, focus: $emailFocused, inline: true)
            AccountField(title: "Password", value: $password, kind: signup ? .newPassword : .password,
                         submit: submitCredentials, focus: $passwordFocused, inline: true)
        }
        .fixedSize(horizontal: false, vertical: true)
        .id(FormAnchor.fields)
        if signup {
            Text("Use at least 6 characters.")
                .font(.footnote)
                .foregroundStyle(AccountTone.detail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
        } else if !isReview {
            AccountLink("Forgot password?") { move(to: .reset) }
                .foregroundStyle(AccountTone.detail)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.top, 2)
        }

        Spacer(minLength: 12)
        Button(signup ? "Create account" : "Log in", action: submitCredentials)
            .buttonStyle(JNPrimaryButton())
            // Leave room for the bottom safe area when scrolling up to the keyboard.
            .padding(.bottom, emailFocused || passwordFocused ? 36 : 10)
            .id(FormAnchor.submit)
            .padding(.bottom, typeSize.isAccessibilitySize ? 6 : 0)
        if !isReview {
            Button { move(to: signup ? .login : .signup) } label: {
                Text(signup ? "Already have an account? **Log in**" : "New here? **Create an account**")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, typeSize.isAccessibilitySize ? 12 : 0)
        }
        if !isInitialSetup { policies }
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
        let height: CGFloat = page == .login ? 48 : 56
        return VStack(spacing: 12) {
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
                    try await loginClient.signInWithIdToken(
                        credentials: .init(provider: .apple, idToken: idToken)
                    )
                }
            }
            .signInWithAppleButtonStyle(.black)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.24)).allowsHitTesting(false))

            Button {
                perform {
                    // Choose the client before presenting Google. A dismissed
                    // review must never fall through to the installed account.
                    #if JN_FIRST_SESSION_REVIEW
                    if let reviewLogin {
                        guard !reviewLogin.closed,
                              let credentials = try await reviewLogin.googleSignIn.authorize(privateSession: true)
                        else { return }
                        try await reviewLogin.exchangeGoogleIDToken(credentials)
                        return
                    }
                    #endif
                    let auth = manager.client.auth
                    guard let credentials = try await googleSignIn.authorize(privateSession: false) else { return }
                    try await auth.signInWithIdToken(credentials: credentials)
                }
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
                .frame(maxWidth: .infinity, minHeight: height)
                .background(Color(white: 0.095), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.15)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var policies: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                terms
                Text("·").accessibilityHidden(true)
                privacy
            }
            VStack(spacing: 4) {
                terms
                privacy
            }
        }
        .tint(AccountTone.detail)
        .foregroundStyle(AccountTone.detail)
        .font(.footnote)
    }

    private var terms: some View {
        Link(destination: HelpLink.terms) {
            Text("Terms of Use").underline().frame(minHeight: 44)
        }
    }

    private var privacy: some View {
        Link(destination: HelpLink.privacy) {
            Text("Privacy Policy").underline().frame(minHeight: 44)
        }
    }

    // Only the app's AuthSessionStore advances an authenticated user to Home.
    private func move(to next: AccountStep) {
        guard !isReview || next == .connected || next == .login else { return }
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
                try await loginClient.signIn(email: email, password: password)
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
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                return
            } catch let error as ASAuthorizationError where error.code == .canceled {
                return
            } catch GoogleSignInFlow.Failure.unexpectedPermissions {
                message = String(localized: "JustNoise only needs your Google identity and email. Google returned different permissions. Try another sign-in method.")
            } catch let error as AuthError where error.errorCode == .emailNotConfirmed && page == .login && !isReview {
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

#Preview("After pairing") {
    SignInView(isInitialSetup: true)
        .environmentObject(SupabaseManager.shared)
}

#Preview("Returning user") {
    SignInView()
        .environmentObject(SupabaseManager.shared)
}

#if DEBUG
#Preview("Create account") {
    SignInView(previewingSignupFrom: .login)
        .environmentObject(SupabaseManager.shared)
}
#endif
