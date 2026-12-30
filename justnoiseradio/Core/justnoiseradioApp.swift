//
//  JustNoiseApp.swift
//
import SwiftUI
import AppTrackingTransparency
import PostHog
import Supabase

final class ScheduleTransferDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        guard identifier == ScheduledStartUpload.identifier else { completionHandler(); return }
        ScheduledStartUpload.shared.reconnect(completionHandler)
    }
}

@main
struct JustNoiseApp: App {
    static let analyticsToken = "phc_getaoYoT7aGkEbiDW8oRlFijWJhLIIgJhYjquD6Be3e"
    @UIApplicationDelegateAdaptor(ScheduleTransferDelegate.self) private var transferDelegate

    @StateObject private var nfcViewModel        = NFCViewModel()
    @StateObject private var subscriptionManager = SubscriptionManager()
    @StateObject private var authSessionStore    = AuthSessionStore()

    @AppStorage("hasCompletedOnboarding") var hasCompletedOnboarding = false
    @AppStorage(JNOnboarding.pendingKey) private var pendingSetup = false
    @AppStorage(LocalAccountDataCleaner.cleanupFallbackDefaultsKey)
    private var hasAccountCleanupFallback = false

    @State private var showPasswordUpdate = false
    @State private var resetToken: String?
    @State private var accountCleanupError: String?
    @State private var isRetryingAccountCleanup = false

    init() {
        LegacyReminderCleanup.cancelPending()

        let config = PostHogConfig(
            apiKey: Self.analyticsToken,
            host:  "https://us.i.posthog.com"
        )
        config.captureApplicationLifecycleEvents = true
        config.captureScreenViews = true
        #if ECHO_ENABLED
        config.sessionReplay = false
        #endif
        #if DEBUG
        config.flushAt = 1
        config.flushIntervalSeconds = 5
        config.debug = true
        #else
        config.flushAt = 20
        config.flushIntervalSeconds = 10
        #endif
        let accountCleanupPending = LocalAccountDataCleaner().hasPendingCleanup
        let analyticsState = JustNoiseAnalyticsRuntime.prepareSharedColdLaunch(
            config: config,
            accountCleanupPending: accountCleanupPending
        )
        let cachedOwner = SupabaseManager.shared.client.auth.currentSession?.user.id.uuidString
        if case .started = analyticsState {
            let sdk = PostHogSDK.shared
            let previous = sdk.getDistinctId()
            if UUID(uuidString: previous) != nil && previous != cachedOwner && !sdk.isOptOut() {
                sdk.reset()
            }
            if sdk.isOptOut() || cachedOwner == nil || ScheduledStartQueue.shared?.owner != cachedOwner {
                ScheduledStartUpload.shared.purge()
            }
        } else {
            ScheduledStartUpload.shared.purge()
        }
    }

    @Environment(\.scenePhase) private var scenePhase

    private var startupSplash: some View {
        Color.black.ignoresSafeArea()
            .overlay {
                Image(decorative: "Justnoise_logo_nav")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 25)
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    var body: some Scene {
        WindowGroup {
            Group {

                if let accountCleanupError {
                    accountCleanupGate(message: accountCleanupError)
                } else if hasAccountCleanupFallback && nfcViewModel.isHydrated {
                    accountCleanupGate(
                        message: "Account cleanup must finish before JustNoise can continue."
                    )
                } else if hasAccountCleanupFallback || !nfcViewModel.isHydrated {
                    Group {
                        if hasAccountCleanupFallback {
                            Color.black.ignoresSafeArea().overlay {
                                ProgressView("Finishing account cleanup…")
                                    .foregroundStyle(.white)
                            }
                        } else {
                            startupSplash
                        }
                    }
                    .task {
                        await prepareAccountDataForUse()
                    }

                } else if !hasCompletedOnboarding {
                    OnboardingView()
                        .environmentObject(nfcViewModel)
                        .environmentObject(subscriptionManager)

                } else if !nfcViewModel.isActivated {
                    NFCActivationView()
                        .environmentObject(nfcViewModel)
                        .environmentObject(subscriptionManager)

                } else if authSessionStore.state == .resolving {
                    startupSplash

                } else if authSessionStore.state == .signedOut {
                    NavigationView {
                        SignInView(isInitialSetup: pendingSetup)
                            .environmentObject(subscriptionManager)
                    }
                    // Schedules can still fire while signed out. Keep recovery independent of login.
                    .safeAreaInset(edge: .bottom) {
                        if nfcViewModel.isAppsBlocked {
                            EmergencyUnzapButton(showTitle: true)
                                .environmentObject(nfcViewModel)
                                .buttonStyle(.bordered)
                                .tint(.white)
                        }
                    }
                    .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
                        guard scenePhase == .active,
                              JNShared.suite.bool(forKey: SharedKeys.isAppsBlockedKey) != nfcViewModel.isAppsBlocked
                        else { return }
                        Task { await nfcViewModel.foregroundResync() }
                    }

                } else if let account = authSessionStore.state.authenticatedAccount {
                    if nfcViewModel.historyOwner == account.id {
                        AuthenticatedContainerView(account: account)
                            .id(account.id)
                            .environmentObject(nfcViewModel)
                            .environmentObject(subscriptionManager)
                    } else {
                        startupSplash
                    }
                }
            }
            .preferredColorScheme(.dark)
            .onAppear {
                Task { await subscriptionManager.updateSubscriptionStatus() }

                if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        requestTrackingPermission()
                    }
                }
            }
            .onChange(of: authSessionStore.state, initial: true) { previous, state in
                guard state != .resolving else { return }
                let owner = state.authenticatedAccount?.id
                let prior = previous.authenticatedAccount?.id
                if owner == nil || (prior != nil && prior != owner) ||
                    (ScheduledStartQueue.shared?.owner.map { $0 != owner?.uuidString } ?? false) {
                    ScheduledStartUpload.shared.purge()
                    if JustNoiseAnalyticsRuntime.shared.isRunning, !PostHogSDK.shared.isOptOut() {
                        PostHogSDK.shared.reset()
                    }
                }
                nfcViewModel.selectHistoryOwner(owner)
            }
            .onChange(of: scenePhase) { _, newPhase in
                guard newPhase == .active else { return }
                guard LocalAccountDataCleaner().hasPendingCleanup == false else { return }

                if !nfcViewModel.isHydrated {
                    nfcViewModel.hydrateOnLaunch()
                }
                Task { await nfcViewModel.foregroundResync() }
            }
            .fullScreenCover(isPresented: $showPasswordUpdate, onDismiss: { resetToken = nil }) {
                PasswordUpdateView(token: resetToken)
                    .id(resetToken)
                    .environmentObject(SupabaseManager.shared)
            }
            .environmentObject(SupabaseManager.shared)
            .environmentObject(authSessionStore)
            .onOpenURL { url in
                guard url.scheme == "justnoise" else { return }
                switch url.host {
                case "open":
                    break
                case "reset-password":
                    resetToken = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                        .queryItems?.first(where: { $0.name == "code" })?.value
                    showPasswordUpdate = true
                default:
                    break
                }
            }
        }
    }

    @MainActor
    private func prepareAccountDataForUse() async {
        guard isRetryingAccountCleanup == false else { return }
        isRetryingAccountCleanup = true
        accountCleanupError = nil
        defer { isRetryingAccountCleanup = false }

        switch await retryPendingAccountDeletionCleanupIfNeeded() {
        case .notNeeded:
            if nfcViewModel.isHydrated == false {
                nfcViewModel.hydrateOnLaunch()
            }
        case .completed:
            // Cleanup already reset the in-memory state. Do not rehydrate deleted data.
            break
        case .blocked(let message):
            accountCleanupError = message
        }
    }

    @MainActor
    private func retryPendingAccountDeletionCleanupIfNeeded() async -> StartupAccountCleanupOutcome {
        let cleaner = LocalAccountDataCleaner()
        guard cleaner.hasPendingCleanup else { return .notNeeded }

        let coordinator = AccountDeletionCoordinator(
            remoteDeleter: AccountDeletionService(
                functionURL: SupabaseManager.shared.deleteAccountFunctionURL
            ),
            cleaner: cleaner,
            systemEffects: LiveAccountDeletionSystemEffects(nfcViewModel: nfcViewModel),
            identityResetter: LiveAccountDeletionIdentityResetter(),
            authSignOut: LiveAccountDeletionAuthSignOut(),
            setSignedOut: {
                authSessionStore.transitionToSignedOutAfterConfirmedDeletion()
            }
        )

        do {
            try await coordinator.retryPendingLocalCleanupIfNeeded()
            return .completed
        } catch {
            // The marker remains and product data stays behind this blocking gate.
            return .blocked(error.localizedDescription)
        }
    }

    @ViewBuilder
    private func accountCleanupGate(message: String) -> some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 18) {
                Text("Finishing account cleanup")
                    .font(.headline)
                    .foregroundStyle(.white)
                Text(message)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.72))
                Button("Retry") {
                    Task { await prepareAccountDataForUse() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    isRetryingAccountCleanup
                        || authSessionStore.state.authenticatedAccount != nil
                )
            }
            .padding(32)
        }
    }
}

private enum StartupAccountCleanupOutcome {
    case notNeeded
    case completed
    case blocked(String)
}

func requestTrackingPermission() {
    ATTrackingManager.requestTrackingAuthorization { _ in }
}

// MARK: - No-survey Authenticated Container
struct AuthenticatedContainerView: View {
    let account: AuthenticatedAccount
    @EnvironmentObject var nfcViewModel: NFCViewModel
    @EnvironmentObject var subscriptionManager: SubscriptionManager

    var body: some View {
        ContentView()
            .onAppear {
                DeviceActivityBridge.resumeAfterAccountSignIn()
                nfcViewModel.resumeAfterAccountSignIn()
                Task { await subscriptionManager.updateSubscriptionStatus() }

                var props: [String: Any] = [:]
                if let email = account.email { props["email"] = email }
                JustNoiseAnalyticsRuntime.shared.identify(
                    account.id.uuidString,
                    userProperties: props
                )
                if JustNoiseAnalyticsRuntime.shared.isRunning, !PostHogSDK.shared.isOptOut() {
                    ScheduledStartQueue.shared?.configure(token: JustNoiseApp.analyticsToken, distinctID: account.id.uuidString)
                }
            }
    }
}
