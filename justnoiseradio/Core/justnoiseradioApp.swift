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

    #if JN_FIRST_SESSION_REVIEW
    @State private var replayBeforeSignIn = false
    @State private var showWelcomePreview = ProcessInfo.processInfo.arguments.contains("--review-welcome")
    #endif
    @State private var showPasswordUpdate = false
    @State private var resetToken: String?
    @State private var accountCleanupError: String?
    @State private var isRetryingAccountCleanup = false
    @State private var needsSessionRecovery = false
    @State private var workspaceUnavailable = false
    private let upgradeOwner: UUID?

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
        let cachedID = SupabaseManager.shared.client.auth.currentSession?.user.id
        let cachedOwner = cachedID?.uuidString
        upgradeOwner = FocusWorkspace.continuingOwner(cached: cachedID, scheduler: ScheduledStartQueue.shared?.owner)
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

    private var launchPhase: LaunchReveal.Phase {
        if accountCleanupError != nil || workspaceUnavailable || hasAccountCleanupFallback ||
            needsSessionRecovery || showPasswordUpdate { return .bypass }
        guard nfcViewModel.isHydrated else { return .waiting }
        guard hasCompletedOnboarding && nfcViewModel.isActivated else { return .ready }
        switch authSessionStore.state {
        case .resolving: return .waiting
        case .signedOut: return nfcViewModel.isAppsBlocked ? .bypass : .ready
        case .signedIn(let account): return nfcViewModel.historyOwner == account.id ? .ready : .waiting
        }
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                if let accountCleanupError {
                    accountCleanupGate(message: accountCleanupError)
                } else if workspaceUnavailable {
                    VStack(spacing: 20) {
                        Text("Your focus settings couldn’t be loaded.")
                        Button("Try again") { openWorkspace() }
                        if nfcViewModel.isAppsBlocked { sessionRecoveryActions }
                    }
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
                            LaunchSurface()
                        }
                    }
                    .task(id: authSessionStore.state) {
                        await prepareAccountDataForUse()
                    }

                } else if !hasCompletedOnboarding || !nfcViewModel.isActivated {
                    OnboardingView()
                        .environmentObject(nfcViewModel)
                        .environmentObject(subscriptionManager)
                        #if JN_FIRST_SESSION_REVIEW
                        .onAppear { OnboardingReviewLaunch.requested = false }
                        #endif

                } else if authSessionStore.state == .resolving {
                    LaunchSurface()

                } else if authSessionStore.state == .signedOut {
                    NavigationView {
                        SignInView(isInitialSetup: pendingSetup)
                            .environmentObject(subscriptionManager)
                    }
                    #if JN_FIRST_SESSION_REVIEW
                    .onAppear {
                        if OnboardingReviewLaunch.requested && pendingSetup && !nfcViewModel.isAppsBlocked {
                            replayBeforeSignIn = true
                        }
                        OnboardingReviewLaunch.requested = false
                    }
                    .fullScreenCover(isPresented: $replayBeforeSignIn) {
                        ReviewIntroduction { replayBeforeSignIn = false }
                            .overlay(alignment: .topTrailing) {
                                Button("Close onboarding preview", systemImage: "xmark") {
                                    replayBeforeSignIn = false
                                }
                                .labelStyle(.iconOnly)
                                .frame(width: 44, height: 44)
                                .padding(.trailing, 20)
                                .tint(.white)
                            }
                    }
                    .onChange(of: nfcViewModel.isAppsBlocked) { _, blocked in
                        if blocked { replayBeforeSignIn = false }
                    }
                    #endif
                    // A session may still be running if authentication expired.
                    .safeAreaInset(edge: .bottom) {
                        if nfcViewModel.isAppsBlocked {
                            sessionRecoveryActions
                        }
                    }
                    .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
                        guard scenePhase == .active,
                              JNShared.suite.bool(forKey: SharedKeys.isAppsBlockedKey) != nfcViewModel.isAppsBlocked
                        else { return }
                        Task { await nfcViewModel.foregroundResync() }
                    }

                } else if let account = authSessionStore.state.authenticatedAccount {
                    if needsSessionRecovery {
                        VStack(spacing: 24) {
                            Text("End the current session to switch accounts.")
                                .multilineTextAlignment(.center)
                            sessionRecoveryActions
                        }
                        .padding(32)
                    } else if nfcViewModel.historyOwner == account.id {
                        AuthenticatedContainerView(account: account)
                            .id(account.id)
                            .environmentObject(nfcViewModel)
                            .environmentObject(subscriptionManager)
                    } else {
                        LaunchSurface()
                    }
                }
                LaunchReveal(phase: launchPhase)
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
                guard nfcViewModel.isHydrated, !LocalAccountDataCleaner().hasPendingCleanup else { return }
                openWorkspace()
            }
            .onChange(of: nfcViewModel.isAppsBlocked) { _, blocked in
                if needsSessionRecovery && !blocked { openWorkspace() }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
                Task { await prepareAccountDataForUse() }
            }
            .onChange(of: scenePhase) { _, newPhase in
                guard newPhase == .active else { return }
                guard UIApplication.shared.isProtectedDataAvailable,
                      !LocalAccountDataCleaner().hasPendingCleanup else { return }

                guard nfcViewModel.isHydrated else {
                    Task { await prepareAccountDataForUse() }
                    return
                }
                if authSessionStore.state.authenticatedAccount?.id != nfcViewModel.historyOwner {
                    openWorkspace()
                }
                guard !workspaceUnavailable, authSessionStore.state != .resolving else { return }
                Task { await nfcViewModel.foregroundResync() }
            }
            #if JN_FIRST_SESSION_REVIEW
            .fullScreenCover(isPresented: $showWelcomePreview) {
                WelcomeScreenPreview()
            }
            .onChange(of: showPasswordUpdate) { _, requested in
                if requested { showWelcomePreview = false }
            }
            #endif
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
    private var sessionRecoveryActions: some View {
        VStack(spacing: 12) {
            Button("Scan to end session") { nfcViewModel.startScanning(purpose: .sessionToggle) }
                .buttonStyle(.borderedProminent)
            EmergencyUnzapButton(showTitle: true)
        }
        .environmentObject(nfcViewModel)
        .alert(item: $nfcViewModel.activeAlert) { alert in
            switch alert {
            case .error(let item):
                return Alert(title: item.title, message: item.message,
                             dismissButton: .default(Text("OK"), action: item.dismissAction))
            }
        }
    }

    @MainActor
    private func openWorkspace() {
        guard authSessionStore.state != .resolving, UIApplication.shared.isProtectedDataAvailable,
              !LocalAccountDataCleaner().hasPendingCleanup else { return }
        let owner = authSessionStore.state.authenticatedAccount?.id
        let shared = JNShared.suite
        guard FocusWorkspace.prepareUpgrade(launchOwner: upgradeOwner, signedIn: owner,
                                             local: .standard, shared: shared) else {
            // An actual storage failure must never leave a session stuck behind
            // the retry screen. Recovery needs the timer and activation only.
            nfcViewModel.selectHistoryOwner(nil)
            nfcViewModel.loadActivationStatus()
            nfcViewModel.restoreBlockingState(from: shared)
            needsSessionRecovery = nfcViewModel.isAppsBlocked
            workspaceUnavailable = true
            return
        }
        workspaceUnavailable = false
        let change = FocusSessionTransition.coordinated(in: shared) {
            FocusWorkspace.beginTransition(to: owner, in: shared)
        }
        if change == .replace {
            DeviceActivityBridge.quiesceForAccountDeletion()
            FocusWorkspace.finishTransition(to: owner, in: shared)
        }
        // Never attach a previous user's running session to a different UUID.
        // Keep physical restrictions and recovery available through auth expiry.
        needsSessionRecovery = change == .recover
        nfcViewModel.selectHistoryOwner(needsSessionRecovery ? nil : owner)
        if !nfcViewModel.isHydrated { nfcViewModel.hydrateOnLaunch() }
        nfcViewModel.restoreBlockingState(from: shared)
        if let owner, !needsSessionRecovery, hasCompletedOnboarding, pendingSetup {
            UserDefaults.standard.set(true, forKey: FocusWorkspace(owner: owner).key(JNOnboarding.pendingKey))
            pendingSetup = false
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
            openWorkspace()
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
        ContentView(firstZapSession: FirstZapSession(workspace: FocusWorkspace(owner: account.id)))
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
