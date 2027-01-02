#if JN_FIRST_SESSION_REVIEW
import Foundation
import os
import Supabase
import SwiftUI

/// The review never reads the app's Keychain (including legacy session migrations).
/// Closing the store also rejects late writes from a provider sheet or network call.
final class ReviewAuthStorage: AuthLocalStorage {
    static let key = "justnoise.onboarding-review"
    private let entries = OSAllocatedUnfairLock<[String: Data]?>(initialState: [:])

    func store(key: String, value: Data) throws {
        entries.withLock { $0?[key] = value }
    }

    func retrieve(key: String) throws -> Data? {
        entries.withLock { $0?[key] }
    }

    func remove(key: String) throws {
        entries.withLock { $0?[key] = nil }
    }

    func discard() {
        entries.withLock { $0 = nil }
    }
}

@MainActor
final class ReviewLogin: ObservableObject {
    let owner: UUID
    let auth: AuthClient
    private let storage = ReviewAuthStorage()
    private let transport: URLSession
    let googleSignIn = GoogleSignInFlow()
    private(set) var closed = false

    init(owner: UUID, manager: SupabaseManager = .shared, configuration: URLSessionConfiguration = .ephemeral) {
        self.owner = owner
        let transport = URLSession(configuration: configuration)
        self.transport = transport
        auth = AuthClient(
            url: manager.supabaseURL.appending(path: "auth/v1"),
            headers: ["apikey": manager.supabaseKey, "Authorization": "Bearer \(manager.supabaseKey)"],
            flowType: .pkce, storageKey: ReviewAuthStorage.key, localStorage: storage,
            fetch: { try await transport.data(for: $0) }, autoRefreshToken: false
        )
    }

    enum Result { case ignore, mismatch, proceed }

    func receive(_ event: AuthSessionEvent) -> Result {
        guard !closed, event.kind == .signedIn, let account = event.account else { return .ignore }
        guard account.id == owner else {
            try? storage.remove(key: ReviewAuthStorage.key)
            return .mismatch
        }
        close()
        return .proceed
    }

    func exchangeGoogleIDToken(_ credentials: OpenIDConnectCredentials) async throws {
        guard !closed, !Task.isCancelled else { return }
        try await auth.signInWithIdToken(credentials: credentials)
    }

    func close() {
        closed = true
        googleSignIn.cancel()
        storage.discard()
        transport.invalidateAndCancel()
    }

    deinit {
        storage.discard()
        transport.invalidateAndCancel()
    }
}

extension EnvironmentValues {
    @Entry var onboardingReviewLogin: ReviewLogin? = nil
}

/// Never replay the story a second time after a fresh installation signs in.
@MainActor enum OnboardingReviewLaunch {
    static var requested = ProcessInfo.processInfo.arguments.contains("--review-onboarding")
}

/// Show the real welcome layout without starting pairing or a new sign-in.
struct WelcomeScreenPreview: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            SignInView(isInitialSetup: true)
        }
        // Disabling the view would also pause WelcomeFilm.
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.35), in: Circle())
            }
            .accessibilityLabel("Close welcome preview")
            .padding(.top, 4)
            .padding(.trailing, 20)
        }
        .preferredColorScheme(.dark)
    }
}

/// Reuse the non-persisting pairing reader for an interrupted sign-up and for Settings.
struct ReviewIntroduction: View {
    let finish: () -> Void
    @State private var paired = false
    @State private var tint = JNStoryIllustrations.tint(for: 0)

    var body: some View {
        if paired {
            ZapConnectionView(tint: tint, freshScan: true, onContinue: finish)
        } else {
            ReviewPairingView(onScanTint: { tint = $0 }) { paired = true }
        }
    }
}

struct OnboardingReview: View {
    @StateObject private var login: ReviewLogin
    @State private var accessConfirmed = false
    @State private var mismatch = false
    @Environment(\.dismiss) private var dismiss
    let finish: () -> Void

    init(owner: UUID, finish: @escaping () -> Void) {
        _login = StateObject(wrappedValue: ReviewLogin(owner: owner))
        self.finish = finish
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if !accessConfirmed {
                ReviewIntroduction { accessConfirmed = true }
            } else {
                NavigationStack {
                    SignInView(isInitialSetup: true)
                        .environment(\.onboardingReviewLogin, login)
                }
                .task {
                    for await event in AuthSessionEventSource.live(auth: login.auth).events {
                        guard !Task.isCancelled else { return }
                        switch login.receive(event) {
                        case .ignore: continue
                        case .mismatch: mismatch = true
                        case .proceed:
                            finish()
                            return
                        }
                    }
                }
                .alert("Use your current account", isPresented: $mismatch) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("Sign in with the same account you use in JustNoise. Your original session is still open.")
                }
            }

            Button {
                login.close()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close onboarding preview")
            .padding(.top, 4)
            .padding(.trailing, 20)
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onDisappear { if accessConfirmed { login.close() } }
    }
}
#endif
