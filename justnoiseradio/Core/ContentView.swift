// ContentView.swift

import SwiftUI
import StoreKit
import FamilyControls
import Combine
import UIKit

struct AlertItem: Identifiable {
    let id = UUID()
    let title: Text
    let message: Text?
    let dismissAction: (() -> Void)?
    var retryScan: (() -> Void)?
}

enum JustNoiseWordmark {
    static let assetName = "jn_intro_logo"

    private static var image: some View {
        Image(assetName)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .accessibilityLabel("JustNoise")
    }

    static var toolbar: some View { image.frame(height: 18).foregroundStyle(.white) }
    static let launchAsset = "jn_launch_chrome"
    static let launchRim = "jn_launch_rim"

    static var splash: some View {
        Image(launchAsset).renderingMode(.original).resizable()
            .interpolation(.high)
            .frame(width: 25 * 397 / 79.0, height: 25)
    }

    static func onboarding(filmProgress: Double) -> some View {
        image.frame(width: 92)
            .foregroundStyle(.white.opacity(0.42 + 0.54 * filmProgress))
            .shadow(color: .black.opacity(0.38 * filmProgress), radius: 3, y: 1)
    }
}

struct ContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @EnvironmentObject var nfcViewModel: NFCViewModel
    #if ECHO_ENABLED
    @EnvironmentObject private var auth: AuthSessionStore
    @State private var echo = EchoHost()
    @ObservedObject private var echoGate = EchoReturnGate.shared
    @State private var echoOrigin = CGPoint.zero
    @State private var checkedForeground = false

    private var identity: EchoIdentity? {
        nfcViewModel.echoIdentity(accountID: auth.state.authenticatedAccount?.id)
    }

    private var showingEcho: Bool { echo.session?.presented == true }

    private var canInvite: Bool {
        scenePhase == .active && checkedForeground && authorizationStatus.allowsBlocking
            && !showingEcho && !showFirstZapGuide && !showCoachMarks && !showStartFirstSessionPrompt && !showSessionComplete
            && activeSheet == nil && nfcViewModel.activeAlert == nil && !nfcViewModel.scanningZap
    }

    private var echoRubEntry: EchoRubEntry? {
        guard canInvite, let key = identity, echoGate.exhausted != key else { return nil }
        return EchoRubEntry(identity: key) { origin in
            // A scan, account change or background transition can interrupt the reveal.
            guard canInvite, identity == key, echoGate.exhausted != key else { return }
            echoOrigin = origin
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.32)) {
                echo.open(key) { [weak auth, weak nfcViewModel] in
                    nfcViewModel?.echoIdentity(accountID: auth?.state.authenticatedAccount?.id) == key
                }
            }
        }
    }
    #endif
    @State private var authorizationStatus = AuthorizationCenter.shared.authorizationStatus

    enum ActiveSheet: Identifiable, Hashable {
        case appControl, modeTargets(UUID), newMode, settings
        var id: Self { self }
    }

    @State private var activeSheet: ActiveSheet?
    @State private var selectedTab: MainTab = .home
    @State private var mirrorCancellable: AnyCancellable?
    @State private var showSessionComplete = false
    @State private var completionPrompt: CompletionSchedulePrompt?
    @State private var completedSessionDuration: TimeInterval = 0
    @State private var completedByEmergency = false
    @State private var requestsReviewOnCompletion = false
    @State private var completedSessionModeIndex = 0
    @State private var completedSessionModeName: String = "Focus"

    // MARK: - Coach Marks
    @AppStorage("hasCompletedCoachMarks") private var hasCompletedCoachMarks: Bool = false
    @State private var showCoachMarks = false
    @State private var coachStep = 0

    enum TourPhase { case preStart, running, none }
    @State private var tourPhase: TourPhase = .none
    @State private var showStartFirstSessionPrompt = false
    @AppStorage(JNOnboarding.pendingKey) private var pendingSetup = false
    private let firstZapSession: FirstZapSession

    init(firstZapSession: FirstZapSession = FirstZapSession()) {
        self.firstZapSession = firstZapSession
        _pendingSetup = AppStorage(wrappedValue: false, firstZapSession.pendingKey, store: firstZapSession.defaults)
    }
    @State private var firstZapPhase: FirstZapPhase = .closed
    @State private var firstFocus: FirstFocusSetup?
    private var showFirstZapGuide: Bool { firstFocus != nil || firstZapPhase != .closed }
    // Keep idle Home mounted behind the opaque guide. Otherwise removing
    // it exposes the outgoing active screen during the normal Home crossfade.
    private var showActiveHome: Bool { nfcViewModel.isAppsBlocked && !showFirstZapGuide }
    #if JN_FIRST_SESSION_REVIEW
    @State private var reviewAfterSettings = false
    @State private var showOnboardingReview = false

    private var canReviewOnboarding: Bool {
        nfcViewModel.isActivated && nfcViewModel.historyOwner != nil && canNavigate
            && !nfcViewModel.isAppsBlocked && activeSheet == nil && !showSessionComplete
    }
    #endif

    var body: some View {
        zapColumn()
        #if JN_FIRST_SESSION_REVIEW
        .fullScreenCover(isPresented: $showOnboardingReview) {
            if let owner = nfcViewModel.historyOwner {
                OnboardingReview(owner: owner) {
                    guard showOnboardingReview else { return }
                    showOnboardingReview = false
                    mirrorOnceFromAppGroup()
                    guard canReviewOnboarding, nfcViewModel.historyOwner == owner else { return }
                    selectedTab = .home
                    beginFirstSession(review: true)
                }
            }
        }
        #endif
        .sheet(item: $activeSheet, onDismiss: sheetDismissed) { sheet in
            contentForSheet(sheet)
        }
        .alert(item: $nfcViewModel.activeAlert) { unifiedAlert in
            alertForUnified(unifiedAlert)
        }
        .onChange(of: nfcViewModel.historyOwner) { _, _ in
            completionPrompt = nil
            showSessionComplete = false
        }
        .sheet(isPresented: $showSessionComplete, onDismiss: finishCompletion) {
            SessionCompleteCard(
                modeName: completedSessionModeName,
                duration: completedSessionDuration,
                draft: completionPrompt?.draft,
                routine: completionPrompt?.routine,
                modeIndex: completedSessionModeIndex,
                onDone: {
                    showSessionComplete = false
                },
                wasEmergency: completedByEmergency,
                requestsReview: requestsReviewOnCompletion,
                onReviewRequested: {
                    requestsReviewOnCompletion = false
                    ReviewPromptStore().recordPrompt(appVersion: ReviewPromptStore.currentAppVersion())
                }
            )
            .environmentObject(nfcViewModel)
            .presentationDragIndicator(.visible)
            .presentationBackground(Color(white: 0.11))
        }
        .alert("Start your first session now?", isPresented: $showStartFirstSessionPrompt) {
            Button("Not now", role: .cancel) { tourPhase = .none }
            Button("Yes, guide me") {
                selectedTab = .home
                tourPhase = .preStart
                coachStep = 0
                showCoachMarks = true
            }
        } message: {
            Text("We’ll guide you to pick a mode, start, stop, and review it in Timeline.")
        }
        .overlayPreferenceValue(CoachMarkFramesKey.self) { frames in
            let setToShow = CoachMarksFactory.marks(for: tourPhase)
            CoachMarksOverlay(
                isPresented: $showCoachMarks,
                stepIndex: $coachStep,
                marks: setToShow,
                frames: frames,
                onFinish: {
                    showCoachMarks = false
                }
            )
        }
        .accessibilityHidden(showFirstZapGuide)
        .allowsHitTesting(!showFirstZapGuide)
        .overlay {
            if let setup = firstFocus {
                FirstFocusAppsView(mode: setup.draft, authorized: authorizationStatus.allowsBlocking,
                                   close: closeFirstFocus, save: saveFirstFocus, requestAccess: requestAuthorization)
                    .id(setup.draft.id)
            } else if firstZapPhase != .closed {
                FirstZapGuide(
                    phase: firstZapPhase,
                    scanning: nfcViewModel.scanningZap,
                    elapsed: nfcViewModel.elapsedTime,
                    hasSessionClock: nfcViewModel.hasSessionClock,
                    selection: nfcViewModel.selectedMode?.selectedApps,
                    scan: scanFirstZap,
                    close: { firstZapPhase = .closed }
                )
                .transition(reduceMotion ? .identity : .firstZapExit)
            }
        }
        #if ECHO_ENABLED
        .accessibilityHidden(showingEcho)
        .allowsHitTesting(!showingEcho)
        .overlay {
            if let chat = echo.session, chat.presented {
                if scenePhase == .active && checkedForeground && identity == chat.identity {
                    EchoView(session: chat)
                        .privacySensitive()
                        .transition(reduceMotion ? .identity : .echoReveal(from: echoOrigin))
                } else {
                    EchoPalette.paper.ignoresSafeArea()
                }
            }
        }
        .onChange(of: identity, initial: true) { _, key in echo.reconcile(key) }
        .onChange(of: authorizationStatus) { _, status in
            if !status.allowsBlocking { echo.session?.backToZap() }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            checkedForeground = false
            if phase == .active {
                updateAuthorizationStatus()
                mirrorOnceFromAppGroup()
                echo.reconcile(identity)
                checkedForeground = true
            } else if phase == .background {
                echo.session?.voice.cancel()
                if echo.session?.activeCard != nil { echo.session?.closeSheet() }
                echo.session?.cancelAI()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .echoGemsCleared)) { event in
            if let owner = event.object as? UUID { echo.session?.collectionCleared(for: owner) }
        }
        #else
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { updateAuthorizationStatus() }
        }
        #endif
        .onAppear(perform: onAppear)
        .onDisappear(perform: onDisappear)
        .onChange(of: AuthorizationCenter.shared.authorizationStatus) { _, newStatus in
            authorizationStatus = newStatus
        }
        .onChange(of: nfcViewModel.isAppsBlocked) { _, blocked in
            handleBlockStateChange(blocked)
        }
        .onChange(of: hasCompletedCoachMarks) { _, newValue in
            if newValue == false && !nfcViewModel.isAppsBlocked && !showFirstZapGuide {
                hasCompletedCoachMarks = true
                showStartFirstSessionPrompt = true
            }
        }
    }
}

/// Keep both navigation bars at their final size. The opaque idle tabs fade
/// over the fully visible timer as a single layer when a session starts.
struct HomeSessionSurface<Session: View, Idle: View>: View {
    let active: Bool
    @ViewBuilder let session: () -> Session
    @ViewBuilder let idle: () -> Idle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if active {
                session()
                    .compositingGroup()
                    .transition(reduceMotion ? .identity : .asymmetric(insertion: .identity, removal: .opacity))
            } else {
                idle()
                    .compositingGroup()
                    .transition(reduceMotion ? .identity : .opacity)
                    .zIndex(1)
            }
        }
        .background(Color(white: 0.043).ignoresSafeArea())
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.32), value: active)
    }
}

// MARK: - Top-level UI building blocks
private extension ContentView {
    var selectedModeIndex: Int {
        nfcViewModel.modes.firstIndex { $0.id == nfcViewModel.selectedMode?.id } ?? 0
    }

    func zapColumn() -> some View {
        HomeSessionSurface(active: showActiveHome) {
            NavigationStack {
                ActiveZapHome(
                    modeName: authorizationStatus.allowsBlocking ? nfcViewModel.selectedMode?.name : nil,
                    modeIndex: selectedModeIndex,
                    strict: nfcViewModel.strictModeLocked,
                    elapsed: nfcViewModel.elapsedTime,
                    hasSessionClock: nfcViewModel.hasSessionClock,
                    history: nfcViewModel.sessionHistory,
                    scan: tapZap,
                    hold: holdZap,
                    end: { nfcViewModel.startScanning(purpose: .sessionToggle) }
                )
                #if ECHO_ENABLED
                .environment(\.echoRubEntry, echoRubEntry)
                #endif
            }
        } idle: {
            MainTabs(selection: tabSelection, settings: {
                guard canNavigate else { return }
                activeSheet = .settings
            }) {
                IdleZapHome(
                    authorized: authorizationStatus.allowsBlocking,
                    modes: nfcViewModel.modes.map { mode in
                        .init(id: mode.id, name: mode.name, hasTargets: mode.selectedApps.hasBlockingTargets)
                    },
                    selectedID: nfcViewModel.selectedMode?.id,
                    selectMode: { id in
                        guard !nfcViewModel.scanningZap,
                              !StrictMode.sessionRunning(in: JNShared.suite, local: nfcViewModel.isAppsBlocked),
                              AuthorizationCenter.shared.authorizationStatus.allowsBlocking,
                              id != nfcViewModel.selectedMode?.id,
                              let mode = nfcViewModel.modes.first(where: { $0.id == id }) else { return }
                        nfcViewModel.selectMode(mode)
                    },
                    chooseMode: { if canNavigate { activeSheet = .appControl } },
                    createMode: { if canNavigate { activeSheet = .newMode } },
                    scan: tapZap,
                    startWithoutScan: holdZap,
                    selectApps: { id in
                        guard canNavigate else { return }
                        activeSheet = .modeTargets(id)
                    },
                    allowsTilt: idleHomeVisible
                )
            } schedule: {
                SchedulesView()
            } timeline: {
                SessionHistoryView()
            }
        }
    }

    // Home can remain mounted underneath the guide, a sheet or the scanner.
    private var idleHomeVisible: Bool {
        #if JN_FIRST_SESSION_REVIEW
        if showOnboardingReview { return false }
        #endif
        #if ECHO_ENABLED
        if showingEcho { return false }
        #endif
        return selectedTab == .home && activeSheet == nil && !showSessionComplete
            && !showStartFirstSessionPrompt && nfcViewModel.activeAlert == nil && canNavigate
    }

    private var canNavigate: Bool {
        !showCoachMarks && !showFirstZapGuide && !nfcViewModel.scanningZap
            && !StrictMode.sessionRunning(in: JNShared.suite, local: nfcViewModel.isAppsBlocked)
    }

    private var tabSelection: Binding<MainTab> {
        Binding(get: { selectedTab }, set: { tab in
            guard canNavigate else { return }
            selectedTab = tab
        })
    }

    func tapZap() {
        updateAuthorizationStatus()
        if authorizationStatus.allowsBlocking {
            nfcViewModel.startScanning(purpose: .sessionToggle)
        } else {
            requestAuthorization()
        }
    }

    func holdZap() {
        Task {
            if !nfcViewModel.isAppsBlocked {
                if !AuthorizationCenter.shared.authorizationStatus.allowsBlocking {
                    do {
                        try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
                    } catch {
                        await MainActor.run {
                            nfcViewModel.setError(.unknown(description: "Authorization failed: \(error.localizedDescription)"))
                        }
                        return
                    }
                    if !AuthorizationCenter.shared.authorizationStatus.allowsBlocking {
                        await MainActor.run {
                            nfcViewModel.setError(.unknown(description: "Authorization denied. Enable in Settings."))
                        }
                        return
                    }
                }
                nfcViewModel.blockApplications()
            }
        }
    }

}

private extension ContentView {
    func sheetDismissed() {
        #if JN_FIRST_SESSION_REVIEW
        guard reviewAfterSettings else { return }
        reviewAfterSettings = false
        if canReviewOnboarding { showOnboardingReview = true }
        #endif
    }

    @ViewBuilder
    func contentForSheet(_ sheet: ActiveSheet) -> some View {
        switch sheet {
        case .appControl:
            ModesView().environmentObject(nfcViewModel)
                .modeChooserSheet(count: nfcViewModel.modes.count)
        case .modeTargets(let id):
            ModesView(initialTargetModeID: id).environmentObject(nfcViewModel)
                .modeChooserSheet(count: nfcViewModel.modes.count)
        case .newMode:
            CreateModeView(isPresented: Binding(
                get: { activeSheet == .newMode },
                set: { if !$0 && activeSheet == .newMode { activeSheet = nil } }
            ))
            .environmentObject(nfcViewModel)
        case .settings:
            #if JN_FIRST_SESSION_REVIEW
            SettingsView(onTryFirstSession: {
                reviewAfterSettings = true
                activeSheet = nil
            })
            .environmentObject(nfcViewModel)
            #else
            SettingsView()
                .environmentObject(nfcViewModel)
            #endif
        }
    }
}

private struct ModeChooserSheet: ViewModifier {
    let count: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        // The list now has fixed 64-point rows with 4 points between them.
        let height: CGFloat = count == 0 ? 440 : 184 + 68 * CGFloat(count)
        content
            .presentationDetents(count > 3 || typeSize.isAccessibilitySize ? [.large] : [.height(height), .large])
            .presentationDragIndicator(.visible)
    }
}

extension View {
    func modeChooserSheet(count: Int) -> some View {
        modifier(ModeChooserSheet(count: count))
    }
}

/// Keep recovery available without opening account settings during a Zap.
struct EmergencyUnzapButton: View {
    var showTitle = false
    @EnvironmentObject private var nfcViewModel: NFCViewModel
    @State private var showConfirmation = false

    @State private var challenge: EmergencyChallenge?

    var body: some View {
        Button {
            if nfcViewModel.emergencyUnzapCount > 0 {
                showConfirmation = true
            } else {
                challenge = nfcViewModel.beginEmergencyChallenge()
            }
        } label: {
            if showTitle {
                Label("Emergency Unzap", systemImage: "lifepreserver")
                    .padding(.vertical, 8)
            } else {
                Label("Emergency Unzap", systemImage: "lifepreserver")
                    .labelStyle(.iconOnly)
                    .imageScale(.large)
                    .foregroundStyle(.white)
            }
        }
        .sheet(item: $challenge) { attempt in
            EmergencyMathView(challenge: attempt) { completed in
                challenge = nil
                nfcViewModel.useEmergencyUnzap(challenge: completed)
            }
        }
        .alert("Confirm Emergency Unzap", isPresented: $showConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Yes, Unzap", role: .destructive) {
                nfcViewModel.useEmergencyUnzap()
            }
        } message: {
            Text("This will use one of your emergency tokens (\(nfcViewModel.emergencyUnzapCount) left). Do you want to continue?")
        }
    }
}

// MARK: - Coach marks set builder
private enum CoachMarksFactory {
    static func marks(for phase: ContentView.TourPhase) -> [CoachMark] {
        switch phase {
        case .preStart:
            return [
                CoachMark(targetID: "mode", title: "Pick a Mode",
                          message: "Choose which apps and sites to block for this session."),
                CoachMark(targetID: "scan", title: "Start Your Session",
                          message: "Tap the Zap button to begin.", offset: CGSize(width: 0, height: 16))
            ]
        case .running:
            return [ CoachMark(targetID: "scan", title: "Finish When You’re Done",
                               message: "Tap the Zap button again to end the session.") ]
        case .none:
            return []
        }
    }
}

// MARK: - Behavior (lifecycle & state changes)
private extension ContentView {
    func onAppear() {
        ReviewPromptStore().registerLaunch()
        updateAuthorizationStatus()
        #if JN_FIRST_SESSION_REVIEW
        if OnboardingReviewLaunch.requested {
            OnboardingReviewLaunch.requested = false
            if canReviewOnboarding { showOnboardingReview = true }
        }
        if showOnboardingReview {
            startAppGroupMirror()
            return
        }
        #endif
        let running = StrictMode.sessionRunning(in: JNShared.suite, local: nfcViewModel.isAppsBlocked)
        if firstZapSession.resume(runningID: running ? nfcViewModel.currentSessionId : nil) {
            firstZapPhase = .active
        } else if pendingSetup {
            // Keep the handoff resumable through permission, picker and scan cancellation.
            hasCompletedCoachMarks = true
            // A scheduled session can temporarily take over Home during setup.
            if !running && !showFirstZapGuide {
                beginFirstSession()
            }
        } else if !showFirstZapGuide {
            if !hasCompletedCoachMarks && !nfcViewModel.isAppsBlocked {
                hasCompletedCoachMarks = true
                showStartFirstSessionPrompt = true
            }
        }
        startAppGroupMirror()
    }
    
    func startAppGroupMirror() {
        mirrorCancellable?.cancel()
        mirrorCancellable = Timer
            .publish(every: 3.0, on: .main, in: .common)
            .autoconnect()
            .sink { _ in
                mirrorOnceFromAppGroup()
            }
        
        // Immediate sync on appear to catch any running interval
        mirrorOnceFromAppGroup()
    }

    func onDisappear() {
        #if ECHO_ENABLED
        echo.session?.voice.cancel()
        echo.session?.cancelAI()
        echo.reconcile(identity)
        #endif
        #if JN_FIRST_SESSION_REVIEW
        // A scheduled session must still be able to interrupt the full-screen replay.
        if showOnboardingReview { return }
        #endif
        mirrorCancellable?.cancel()
        mirrorCancellable = nil
    }
    
    func handleBlockStateChange(_ blocked: Bool) {
        if case .error(let pending) = nfcViewModel.activeAlert, pending.retryScan != nil {
            nfcViewModel.activeAlert = nil
        }
        let finishingGuide = !blocked && firstZapPhase == .active
        withAnimation(finishingGuide && !reduceMotion ? .easeInOut(duration: 0.38) : nil) {
            firstZapPhase = firstZapPhase.updated(blocked: blocked, manual: nfcViewModel.hasManualSession)
        }
        #if ECHO_ENABLED
        echo.reconcile(identity)
        #endif
        if blocked {
            #if JN_FIRST_SESSION_REVIEW
            reviewAfterSettings = false
            showOnboardingReview = false
            #endif
            firstZapSession.observeStart(id: nfcViewModel.currentSessionId,
                                         mode: nfcViewModel.selectedMode, phase: firstZapPhase)
            firstFocus = nil
            // Scheduled starts can arrive with any idle tab or sheet visible.
            selectedTab = .home
            activeSheet = nil
            completionPrompt = nil
            showSessionComplete = false
            showStartFirstSessionPrompt = false
            if tourPhase == .preStart {
                tourPhase = .running
                coachStep = 0
                showCoachMarks = true
            } else {
                showCoachMarks = false
            }
        } else {
            tourPhase = .none
            showCoachMarks = false
            completedSessionDuration = nfcViewModel.elapsedTime
            completedSessionModeName = nfcViewModel.selectedMode?.name ?? "Focus"
            completedSessionModeIndex = selectedModeIndex
            let endedByEmergency = nfcViewModel.consumeLastStopWasEmergency()
            let candidate = nfcViewModel.consumeRoutineCandidate()
            completedByEmergency = endedByEmergency
            let scannedID = nfcViewModel.consumeScannedStopID()
            let finishedSetup = firstZapSession.ended(
                scannedID: endedByEmergency ? nil : scannedID,
                review: FirstFocusSetup.isReviewMode(nfcViewModel.selectedMode)
            )
            if finishedSetup {
                selectedTab = .home
                showStartFirstSessionPrompt = false
            }

            if completedSessionDuration >= RoutineSuggestion.minimumDuration {
                // Counts the session locally and decides whether the completion card may hand
                // over to Apple's rating request. Emergency stops never count or ask.
                let eligibleForReview = ReviewPromptStore().recordCompletedSession(
                    duration: completedSessionDuration,
                    interrupted: false,
                    endedByEmergency: endedByEmergency,
                    appVersion: ReviewPromptStore.currentAppVersion()
                )
                // Count a long first session normally, but finish directly on Home.
                guard !finishedSetup else { return }
                completionPrompt = CompletionSchedulePrompt(
                    model: nfcViewModel, candidate: candidate, duration: completedSessionDuration,
                    emergency: endedByEmergency
                )
                requestsReviewOnCompletion = eligibleForReview && completionPrompt?.routine == nil
                showSessionComplete = true
            }
        }
    }

    private func finishCompletion() {
        completionPrompt?.dismiss(in: nfcViewModel)
        completionPrompt = nil
    }

    // Reconcile changes made by the schedule extension.
    func mirrorOnceFromAppGroup() {
        let ud = JNShared.suite
        let blocked = ud.bool(forKey: SharedKeys.isAppsBlockedKey)

        if let t = nfcViewModel.lastLocalModeChangeAt, Date().timeIntervalSince(t) < 1.0 {
            return
        }

        var newSelected: Mode? = nil
        if blocked {
            if let s = ud.string(forKey: SharedKeys.activeModeIdKey),
               let id = UUID(uuidString: s),
               let m = nfcViewModel.modes.first(where: { $0.id == id }) {
                newSelected = m
            }
        } else {
            if let s = ud.string(forKey: SharedKeys.preferredModeIdKey),
               let id = UUID(uuidString: s),
               let m = nfcViewModel.modes.first(where: { $0.id == id }) {
                newSelected = m
            } else {
                newSelected = nfcViewModel.persistedSelection
            }
        }

        var changed = false
        if blocked != nfcViewModel.isAppsBlocked {
            nfcViewModel.isAppsBlocked = blocked
            changed = true
        }
        if let m = newSelected, nfcViewModel.selectedMode?.id != m.id {
            nfcViewModel.selectedMode = m
            changed = true
        }
        #if ECHO_ENABLED
        if blocked && nfcViewModel.hasReplacementStart { changed = true }
        echo.reconcile(identity)
        #endif
        if changed { Task { await nfcViewModel.foregroundResync() } }
    }
}

private extension ContentView {
    func alertForUnified(_ unifiedAlert: UnifiedAlert) -> Alert {
        switch unifiedAlert {
        case .error(let alertItem):
            if let retry = alertItem.retryScan {
                return Alert(
                    title: alertItem.title, message: alertItem.message,
                    primaryButton: .default(Text("Try again"), action: retry),
                    secondaryButton: .cancel()
                )
            }
            return Alert(
                title: alertItem.title,
                message: alertItem.message,
                dismissButton: .default(Text("OK"), action: alertItem.dismissAction)
            )
        }
    }
}

// MARK: - Guided first session
private extension ContentView {
    func beginFirstSession(review: Bool = false) {
        guard !nfcViewModel.isAppsBlocked, !nfcViewModel.scanningZap else { return }
        let selected = nfcViewModel.selectedMode
        // After closing the guide, switching modes must never transfer setup
        // to an unrelated mode on the next launch.
        if !review, let saved = firstZapSession.pendingModeID,
           selected?.id != saved, nfcViewModel.modes.contains(where: { $0.id == saved }) { return }
        let setup = FirstFocusSetup(modes: nfcViewModel.modes, selected: selected, review: review)
        if let setup, setup.needsChoice {
            firstZapPhase = .closed
            firstFocus = setup
            return
        }
        // A saved selection can resume directly at Start, even after closing the app.
        if let setup, setup.targetCount(selected: selected) == 0 {
            nfcViewModel.selectMode(setup.draft)
        }
        if let mode = nfcViewModel.selectedMode, mode.selectedApps.hasBlockingTargets {
            firstZapSession.ready(mode: mode)
            firstZapPhase = .ready
        } else {
            // A custom mode from a previous installation stays editable on Home.
            pendingSetup = false
        }
    }

    func closeFirstFocus() {
        let reviewing = firstFocus?.isReview == true
        firstFocus = nil
        if reviewing && pendingSetup { beginFirstSession() }
    }

    func saveFirstFocus(_ mode: Mode) -> Bool {
        guard !nfcViewModel.scanningZap, nfcViewModel.isActivated, !nfcViewModel.strictModeLocked,
              !StrictMode.sessionRunning(in: JNShared.suite, local: nfcViewModel.isAppsBlocked),
              AuthorizationCenter.shared.authorizationStatus.allowsBlocking,
              var setup = firstFocus else { return false }
        let inserting = setup.isNew
        guard setup.accept(mode, in: nfcViewModel.modes) else { return false }
        if inserting { nfcViewModel.addMode(mode) } else { nfcViewModel.updateMode(mode) }
        nfcViewModel.selectMode(mode)
        guard nfcViewModel.selectedMode?.id == mode.id else { return false }
        firstZapSession.ready(mode: mode)
        firstFocus = nil
        firstZapPhase = .ready
        return true
    }

    func scanFirstZap() {
        guard !nfcViewModel.scanningZap else { return }
        updateAuthorizationStatus()
        if nfcViewModel.isAppsBlocked || authorizationStatus.allowsBlocking {
            nfcViewModel.startScanning(purpose: .sessionToggle)
        } else {
            requestAuthorization()
        }
    }
}

// MARK: - Authorization
private extension ContentView {
    func requestAuthorization() {
        Task {
            do {
                try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
                await MainActor.run {
                    updateAuthorizationStatus()
                    if !authorizationStatus.allowsBlocking {
                        nfcViewModel.setError(.unknown(description: "Authorization denied. Enable in settings or tap Scan again."))
                    }
                }
            } catch {
                await MainActor.run {
                    nfcViewModel.setError(.unknown(description: "Authorization failed: \(error.localizedDescription)"))
                }
            }
        }
    }
    
    @MainActor
    func updateAuthorizationStatus() {
        authorizationStatus = AuthorizationCenter.shared.authorizationStatus
    }
}

struct SessionCompleteCard: View {
    let modeName: String
    let duration: TimeInterval
    let draft: Schedule?
    var routine: RoutineOffer?
    var modeIndex: Int = 0
    @EnvironmentObject private var model: NFCViewModel
    @State private var editing = false
    @State private var recordedScheduleOffer = false
    let onDone: () -> Void
    var wasEmergency: Bool = false
    /// Decided by `ReviewPromptPolicy`; the card never asks on its own.
    var requestsReview: Bool = false
    var onReviewRequested: () -> Void = {}

    @Environment(\.requestReview) private var requestReview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var durationSize: CGFloat = 72

    private var light: Color { HomeLight.color(modeIndex) }
    private var style: SessionCompletionStyle {
        SessionCompletionStyle(modeName: modeName, wasEmergency: wasEmergency)
    }

    private var artworkHeight: CGFloat { typeSize.isAccessibilitySize ? 44 : 96 }
    private var editorContext: ScheduleEditorContext {
        if let routine { return .routine(routine) }
        if let draft { return .sessionComplete(draft.modeId) }
        return .schedules
    }

    private var scheduleOffer: Schedule? {
        guard let draft, !wasEmergency, !model.isAppsBlocked, !model.scheduleStorageUnavailable,
              !model.schedules.contains(where: { $0.modeId == draft.modeId && $0.isUpcoming(at: Date()) })
        else { return nil }
        if let routine {
            guard routine.owner == model.historyOwner, routine.modeID == draft.modeId,
                  model.schedulableMode(id: routine.modeID) != nil else { return nil }
        }
        return draft
    }

    @State private var summaryHeight: CGFloat = 0
    @State private var actionsHeight: CGFloat = 0

    private func showsArtwork(offer: Schedule?) -> Bool {
        style != .emergency && !(typeSize.isAccessibilitySize && offer != nil)
    }

    private func sheetHeight(offer: Schedule?) -> CGFloat {
        if summaryHeight > 0 && actionsHeight > 0 { return summaryHeight + actionsHeight }
        let content: CGFloat = offer == nil ? 280 : 390
        return showsArtwork(offer: offer) ? content + artworkHeight + 12 : content
    }

    var body: some View {
        let offer = scheduleOffer
        // The sheet caps its height on small screens. Only the summary should scroll.
        VStack(spacing: 0) {
            ScrollView {
                summary(offer: offer)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: {
                        summaryHeight = $0
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
            actions(offer: offer)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: {
                    actionsHeight = $0
                }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .background {
            RoundedRectangle(cornerRadius: 44, style: .continuous)
                .fill(Color(white: 0.065)
                    .shadow(.inner(color: light.opacity(0.17), radius: 32))
                    .shadow(.inner(color: light.opacity(0.23), radius: 6, y: -2)))
                .overlay {
                    RadialGradient(colors: [light.opacity(0.36), light.opacity(0.12), .clear],
                                   center: UnitPoint(x: 0.5, y: 1.1), startRadius: 0, endRadius: 310)
                }
                .ignoresSafeArea()
        }
        .presentationCornerRadius(44)
        .presentationDetents([.height(sheetHeight(offer: offer))])
        .sheet(isPresented: $editing) {
            NewScheduleView(initialDraft: draft, context: editorContext).environmentObject(model)
        }
        .task {
            // Let the card settle first; cancelled automatically if it is dismissed sooner.
            guard requestsReview, !wasEmergency, routine == nil else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, !editing else { return }
            requestReview()
            onReviewRequested()
        }
    }

    private func summary(offer: Schedule?) -> some View {
        VStack(spacing: 0) {
            // Make room for the proposed time above the fixed actions at large sizes.
            if showsArtwork(offer: offer) {
                SessionCompleteArtwork(style: style, light: light, reduceMotion: reduceMotion)
                    .scaleEffect(artworkHeight / 108)
                    .frame(height: artworkHeight)
                    .padding(.bottom, 12)
            }
            Text(style.title)
                .font(.title.bold())
                .tracking(-0.4)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: PortableHistoryRules.formatDuration(totalSeconds: duration, style: .summary))
                .font(ZapTimerFont.font(size: durationSize))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .accessibilityLabel("\(Int(duration / 60)) minutes protected")
            Text(modeName)
                .font(.headline)
                .foregroundStyle(Color(white: 0.8))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, typeSize.isAccessibilitySize ? 12 : 24)

            if let offer {
                VStack(spacing: 4) {
                    if let routine {
                        Text("Repeat at \(offer.date, style: .time)?")
                            .font(.title2.weight(.semibold))
                        Text(verbatim: routine.explanation(modeName: modeName))
                            .font(.subheadline)
                            .foregroundStyle(Color(white: 0.8))
                    } else {
                        Text("Same time tomorrow?")
                            .font(.title2.weight(.semibold))
                        Text(offer.date, style: .time)
                            .font(.subheadline)
                            .foregroundStyle(Color(white: 0.8))
                    }
                }
                .onAppear {
                    guard !recordedScheduleOffer else { return }
                    recordedScheduleOffer = true
                    Analytics.capture("schedule_prompt_shown", props: ["source": editorContext.source])
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, typeSize.isAccessibilitySize ? 22 : 32)
    }

    private func actions(offer: Schedule?) -> some View {
        VStack(spacing: 0) {
            if let offer {
                Button(routine == nil ? "Create schedule" : "Choose days") { editing = true }
                    .buttonStyle(JNPrimaryButton())
                    .accessibilityValue(Text(offer.date, style: .time))
                    .padding(.top, typeSize.isAccessibilitySize ? 12 : 20)
                Button(action: onDone) {
                    Text(routine == nil ? "Done" : "Not now")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .padding(.top, 4)
                .padding(.bottom, 8)
            } else {
                Button("Done", action: onDone)
                    .buttonStyle(JNPrimaryButton())
                    .padding(.bottom, 24)
            }
        }
        .padding(.horizontal, 24)
    }
}
