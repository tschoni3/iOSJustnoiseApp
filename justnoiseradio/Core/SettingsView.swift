//
//  SettingsView.swift
//

import SwiftUI

enum HelpLink {
    static let feedback = URL(string: "https://justnoise.featurebase.app/")!
    static let review = URL(string: "https://apps.apple.com/app/id6740924409?action=write-review")!
    static let about = URL(string: "https://justnoise.shop/pages/about-us")!
    static let privacy = URL(string: "https://justnoise.shop/policies/privacy-policy")!
    static let terms = URL(string: "https://justnoise.shop/policies/terms-of-service")!
}

struct SettingsView: View {
    enum Page: Hashable { case strictMode, guide, emergency, account, help }

    @EnvironmentObject var nfcViewModel: NFCViewModel
    @EnvironmentObject var subscriptionManager: SubscriptionManager
    @EnvironmentObject var authSessionStore: AuthSessionStore
    @Environment(\.presentationMode) var presentationMode
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage(SharedKeys.strictModeKey, store: JNShared.suite) private var strictMode = false
    @State private var showIntroduction = false
    #if JN_FIRST_SESSION_REVIEW
    // Opt-in on the local review build only. Never change onboarding or pairing flags.
    @State private var showWelcomePreview = false
    var onTryFirstSession: (() -> Void)? = nil
    private var canTryOnboarding: Bool {
        accountID != nil && nfcViewModel.isActivated && !nfcViewModel.isAppsBlocked && !nfcViewModel.scanningZap
    }
    #endif
    @State var path: [Page] = []
    @State private var protection = SettingsProtectionFlow()

    // Delete state
    @State private var showDeleteConfirm = false
    @State private var showDeleteGemsConfirm = false
    @State private var gemsAccountID: UUID?
    @State private var isDeleting = false
    @State private var isSigningOut = false
    @State private var deleteError: String?

    private var accountID: UUID? { authSessionStore.state.authenticatedAccount?.id }

    private var email: String {
        authSessionStore.state.authenticatedAccount?.email ?? "Not Available"
    }
    private var subscriptionStatus: String {
        subscriptionManager.isProActive ? "JustNoise Pro" : "Free"
    }

    private let deleter = AccountDeletionService(
        functionURL: SupabaseManager.shared.deleteAccountFunctionURL
    )

    var body: some View {
        NavigationStack(path: $path) {
            SettingsList("Settings") {
                Section {
                    NavigationLink(value: Page.strictMode) {
                        LabeledContent("Strict Mode", value: strictMode ? "On" : "Off")
                    }

                    NavigationLink(value: Page.emergency) {
                        LabeledContent("Emergency Unzap", value: "\(nfcViewModel.emergencyUnzapCount) left")
                    }
                }

                Section {
                    NavigationLink(value: Page.account) {
                        LabeledContent("Account and data", value: subscriptionStatus)
                    }

                    Button { showIntroduction = true } label: {
                        SettingsActionLabel("Watch introduction", symbol: "play.circle")
                    }

                    #if JN_FIRST_SESSION_REVIEW
                    Button { showWelcomePreview = true } label: {
                        SettingsActionLabel("Preview welcome screen", symbol: "film")
                    }
                    if let onTryFirstSession, canTryOnboarding {
                        Button(action: onTryFirstSession) {
                            SettingsActionLabel("Try onboarding", symbol: "chevron.forward")
                        }
                    }
                    #endif

                    NavigationLink("Help and about", value: Page.help)
                }
            }
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .strictMode:
                    SettingsList("Strict Mode") {
                        StrictModeSection(running: nfcViewModel.isAppsBlocked, protection: $protection) {
                            path.append(.guide)
                        }
                    }
                case .guide:
                    SettingsProtectionGuide(protection: $protection, running: nfcViewModel.isAppsBlocked)
                case .emergency:
                    EmergencyUnzapInfo(remaining: nfcViewModel.emergencyUnzapCount)
                case .account:
                    accountPage
                case .help:
                    helpPage
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close", systemImage: "xmark") {
                        presentationMode.wrappedValue.dismiss()
                    }
                    .labelStyle(.iconOnly)
                    .tint(.white)
                }
            }
            .fullScreenCover(isPresented: $showIntroduction) {
                OnboardingVideoOverlay()
            }
            #if JN_FIRST_SESSION_REVIEW
            .fullScreenCover(isPresented: $showWelcomePreview) {
                WelcomeScreenPreview()
            }
            #endif
        }
        .preferredColorScheme(.dark)
        .onChange(of: accountID, initial: true) { _, owner in
            showDeleteConfirm = false
            showDeleteGemsConfirm = false
            gemsAccountID = owner.flatMap { id in
                (try? EchoGemStore(accountID: id).hasSavedGems()) == true ? id : nil
            }
        }
        .alert("Error", isPresented: .constant(deleteError != nil)) {
            Button("OK") { deleteError = nil }
        } message: { Text(deleteError ?? "") }
        // Keep the one-shot return scoped to the Settings sheet, including the trip to Shortcuts.
        .onChange(of: scenePhase) {
            if scenePhase == .active { protection.check.returnedToGuide() }
        }
        .onDisappear { protection.reset() }
    }

    private var accountPage: some View {
        SettingsList("Account and data") {
            Section {
                LabeledContent("Email", value: email)
                    .fixedSize(horizontal: false, vertical: true)
                LabeledContent("Subscription", value: subscriptionStatus)
            }

            Section {
                Button("Sign out") {
                    guard !nfcViewModel.scanningZap,
                          !StrictMode.sessionRunning(in: JNShared.suite, local: nfcViewModel.isAppsBlocked) else {
                        deleteError = "Finish your current scan or session before signing out."
                        return
                    }
                    isSigningOut = true
                    Task {
                        defer { isSigningOut = false }
                        do {
                            try await SupabaseManager.shared.signOut()
                        } catch {
                            deleteError = "Couldn’t sign out. Please try again."
                        }
                    }
                }
                .foregroundStyle(.red)
                .disabled(isDeleting || isSigningOut)
            }

            if let owner = gemsAccountID, owner == accountID {
                Section {
                    Button("Delete Saved Gems", role: .destructive) {
                        showDeleteGemsConfirm = true
                    }
                    .disabled(isDeleting)
                    .alert("Delete Saved Gems?", isPresented: $showDeleteGemsConfirm) {
                        Button("Cancel", role: .cancel) {}
                        Button("Delete Gems", role: .destructive) { deleteGems(for: owner) }
                    } message: {
                        Text("This permanently removes all Gems saved for this account on this iPhone.")
                    }
                }
            }

            Section {
                Button("Delete Account", role: .destructive) {
                    showDeleteConfirm = true
                }
                .disabled(isDeleting || isSigningOut || accountID == nil)
                .alert("Delete Account?", isPresented: $showDeleteConfirm, presenting: accountID) { owner in
                    Button("Cancel", role: .cancel) {}
                    Button("Delete", role: .destructive) { Task { await deleteAccountFlow(for: owner) } }
                } message: { _ in
                    Text("This action is permanent and cannot be undone.")
                }
            } footer: {
                Text("Permanently deletes your account and personal data. This cannot be undone.")
            }
        }
    }

    private var helpPage: some View {
        SettingsList("Help and about") {
            Section {
                Link(destination: HelpLink.feedback) {
                    SettingsActionLabel("Feedback & feature requests", symbol: "bubble.left.and.bubble.right")
                }
                Link(destination: HelpLink.review) {
                    SettingsActionLabel("Write a Review", symbol: "star")
                }
            }
            Section {
                Link(destination: HelpLink.about) { SettingsActionLabel("About us") }
                Link(destination: HelpLink.privacy) { SettingsActionLabel("Privacy Policy") }
                Link(destination: HelpLink.terms) { SettingsActionLabel("Terms of Use") }
            }
        }
    }

    // MARK: - Delete Flow
    @MainActor
    private func deleteGems(for owner: UUID) {
        guard !isDeleting, owner == accountID else { return }
        do {
            try EchoGemStore(accountID: owner).removeAll()
            gemsAccountID = nil
            NotificationCenter.default.post(name: .echoGemsCleared, object: owner)
        } catch {
            deleteError = "Couldn’t remove your saved Gems. Please try again."
        }
    }

    @MainActor
    private func deleteAccountFlow(for owner: UUID) async {
        guard !isDeleting, owner == accountID else { return }
        isDeleting = true
        defer { isDeleting = false }

        do {
            let token = await SupabaseManager.shared.currentAccessToken(for: owner)
            guard owner == accountID else { return }
            let coordinator = AccountDeletionCoordinator(
                remoteDeleter: deleter,
                cleaner: LocalAccountDataCleaner(),
                systemEffects: LiveAccountDeletionSystemEffects(nfcViewModel: nfcViewModel),
                identityResetter: LiveAccountDeletionIdentityResetter(),
                authSignOut: LiveAccountDeletionAuthSignOut(),
                setSignedOut: {
                    authSessionStore.transitionToSignedOutAfterConfirmedDeletion()
                }
            )

            try await coordinator.deleteAccount(accountID: owner, accessToken: token)
            presentationMode.wrappedValue.dismiss()
        } catch {
            deleteError = error.localizedDescription
        }
    }
}

struct SettingsList<Content: View>: View {
    let title: LocalizedStringKey
    let content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        List {
            content
                .listRowBackground(Color(white: 0.105))
                .listRowSeparatorTint(.white.opacity(0.10))
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(16)
        .environment(\.defaultMinListRowHeight, 56)
        .scrollContentBackground(.hidden)
        .background(Color(white: 0.043).ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
    }
}

private struct SettingsActionLabel: View {
    let title: LocalizedStringKey
    let symbol: String

    init(_ title: LocalizedStringKey, symbol: String = "arrow.up.right") {
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title).foregroundStyle(.white)
            Spacer(minLength: 0)
            Image(systemName: symbol)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.55))
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }
}

private struct EmergencyUnzapInfo: View {
    let remaining: Int
    @ScaledMetric(relativeTo: .largeTitle) private var digitSize: CGFloat = 96

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 4) {
                    Text(remaining, format: .number)
                        .font(ZapTimerFont.font(size: digitSize))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(remaining == 1 ? "token left" : "tokens left")
                        .font(.title2.weight(.semibold))
                }
                .accessibilityElement(children: .combine)
                Text("Lost your Zap? Tap the life preserver during an active session to stop it. Use one token or, if none remain, solve three math problems.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 320)
            .padding(.horizontal, 24)
            .padding(.vertical, 40)
            .frame(maxWidth: .infinity)
        }
        .background(Color(white: 0.043).ignoresSafeArea())
        .navigationTitle("Emergency Unzap")
        .navigationBarTitleDisplayMode(.large)
    }
}

struct SettingsView_Previews: PreviewProvider {
    static var previews: some View { preview() }

    @MainActor
    static func preview(path: [SettingsView.Page] = []) -> some View {
        SettingsView(path: path)
            .environmentObject(NFCViewModel())
            .environmentObject(SubscriptionManager())
            .environmentObject(
                AuthSessionStore(
                    source: .constant(
                        AuthSessionEvent(
                            kind: .initialSession,
                            account: AuthenticatedAccount(id: UUID(), email: "preview@example.com")
                        )
                    )
                )
            )
    }
}
