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

struct JustnoiseToolbarLogo: View {
    var foregroundColor: Color = .white
    var height: CGFloat = 15

    var body: some View {
        Image("Justnoise_logo_nav")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .foregroundColor(foregroundColor)
    }
}

struct ContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject var nfcViewModel: NFCViewModel
    #if ECHO_ENABLED
    @EnvironmentObject private var auth: AuthSessionStore
    @Environment(\.scenePhase) private var scenePhase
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
    @State private var completionDraft: Schedule?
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
    @State private var firstZapPhase: FirstZapPhase = .closed
    private var showFirstZapGuide: Bool { firstZapPhase != .closed }

    var body: some View {
        ZStack {
            zapColumn()
        }
        .background(Color(white: 0.043).ignoresSafeArea())
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.32), value: nfcViewModel.isAppsBlocked)
        .sheet(item: $activeSheet) { sheet in
            contentForSheet(sheet)
        }
        .alert(item: $nfcViewModel.activeAlert) { unifiedAlert in
            alertForUnified(unifiedAlert)
        }
        .sheet(isPresented: $showSessionComplete) {
            SessionCompleteCard(
                modeName: completedSessionModeName,
                duration: completedSessionDuration,
                draft: completionDraft,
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
            if showFirstZapGuide {
                FirstZapGuide(
                    phase: firstZapPhase,
                    scanning: nfcViewModel.scanningZap,
                    elapsed: nfcViewModel.elapsedTime,
                    selection: nfcViewModel.selectedMode?.selectedApps,
                    scan: {
                        updateAuthorizationStatus()
                        if nfcViewModel.isAppsBlocked || authorizationStatus.allowsBlocking {
                            nfcViewModel.startScanning(purpose: .sessionToggle)
                        } else {
                            requestAuthorization()
                        }
                    },
                    close: { firstZapPhase = .closed }
                )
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
            if newValue == false && !nfcViewModel.isAppsBlocked {
                hasCompletedCoachMarks = true
                showStartFirstSessionPrompt = true
            }
        }
    }
}

// MARK: - Top-level UI building blocks
private extension ContentView {
    var selectedModeIndex: Int {
        nfcViewModel.modes.firstIndex { $0.id == nfcViewModel.selectedMode?.id } ?? 0
    }

    var sessionTransition: AnyTransition {
        reduceMotion ? .identity : .asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.98)),
                                              removal: .opacity)
    }

    @ViewBuilder
    func zapColumn() -> some View {
        if nfcViewModel.isAppsBlocked {
            NavigationStack {
                ActiveZapHome(
                    modeName: authorizationStatus.allowsBlocking ? nfcViewModel.selectedMode?.name : nil,
                    modeIndex: selectedModeIndex,
                    strict: nfcViewModel.strictModeLocked,
                    elapsed: nfcViewModel.elapsedTime,
                    history: nfcViewModel.sessionHistory,
                    scan: tapZap,
                    hold: holdZap,
                    end: { nfcViewModel.startScanning(purpose: .sessionToggle) }
                )
                #if ECHO_ENABLED
                .environment(\.echoRubEntry, echoRubEntry)
                #endif
            }
            .transition(sessionTransition)
        } else {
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
                    }
                )
            } schedule: {
                SchedulesView()
            } timeline: {
                SessionHistoryView()
            }
            .transition(sessionTransition)
        }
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
                activeSheet = nil
                firstZapPhase = .ready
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
        if !authorizationStatus.allowsBlocking { requestAuthorization() }
        if pendingSetup {
            // Complete the handoff only after the actual authenticated Home appears.
            pendingSetup = false
            hasCompletedCoachMarks = true
            if !nfcViewModel.isAppsBlocked, nfcViewModel.selectedMode?.selectedApps.hasBlockingTargets == true {
                firstZapPhase = .ready
            }
        } else if !hasCompletedCoachMarks && !nfcViewModel.isAppsBlocked {
            hasCompletedCoachMarks = true
            showStartFirstSessionPrompt = true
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
        mirrorCancellable?.cancel()
        mirrorCancellable = nil
    }
    
    func handleBlockStateChange(_ blocked: Bool) {
        if case .error(let pending) = nfcViewModel.activeAlert, pending.retryScan != nil {
            nfcViewModel.activeAlert = nil
        }
        firstZapPhase = firstZapPhase.updated(blocked: blocked)
        #if ECHO_ENABLED
        echo.reconcile(identity)
        #endif
        if blocked {
            // Scheduled starts can arrive with any idle tab or sheet visible.
            selectedTab = .home
            activeSheet = nil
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
            completedByEmergency = endedByEmergency

            if completedSessionDuration >= 20 * 60 {
                // Counts the session locally and decides whether the completion card may hand
                // over to Apple's rating request. Emergency stops never count or ask.
                requestsReviewOnCompletion = ReviewPromptStore().recordCompletedSession(
                    duration: completedSessionDuration,
                    interrupted: false,
                    endedByEmergency: endedByEmergency,
                    appVersion: ReviewPromptStore.currentAppVersion()
                )
                completionDraft = nil
                if !nfcViewModel.scheduleStorageUnavailable,
                   let mode = nfcViewModel.selectedMode, mode.selectedApps.hasBlockingTargets,
                   !nfcViewModel.schedules.contains(where: { $0.modeId == mode.id && $0.isUpcoming(at: Date()) }),
                   let date = SessionCompleteCard.tomorrow(start: Date().addingTimeInterval(-completedSessionDuration)) {
                    completionDraft = Schedule(name: mode.name, modeId: mode.id, date: date)
                }
                showSessionComplete = true
            }
        }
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
            } else if let saved = UserDefaults.standard.string(forKey: "selectedModeID"),
                      let m = nfcViewModel.modes.first(where: { $0.id.uuidString == saved }) {
                newSelected = m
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

    // Match the schedule editor’s five-minute grid, in local wall time.
    static func tomorrow(start: Date, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard let day = calendar.date(byAdding: .day, value: 1, to: now) else { return nil }
        let minutes = calendar.component(.minute, from: start)
        return calendar.date(bySettingHour: calendar.component(.hour, from: start),
                             minute: minutes - minutes % 5, second: 0, of: day)
    }

    private var light: Color { HomeLight.color(modeIndex) }
    private var style: SessionCompletionStyle {
        SessionCompletionStyle(modeName: modeName, wasEmergency: wasEmergency)
    }

    private var artworkHeight: CGFloat { typeSize.isAccessibilitySize ? 60 : 96 }
    private var estimatedHeight: CGFloat {
        let content: CGFloat = draft == nil ? 280 : 390
        return wasEmergency ? content : content + artworkHeight + 12
    }

    @State private var measuredHeight: CGFloat?

    var body: some View {
        ScrollView {
            summary
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    ceil(proxy.size.height)
                } action: { height in
                    if height > 0 { measuredHeight = height }
                }
        }
        .scrollBounceBehavior(.basedOnSize)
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
        .presentationDetents([.height(measuredHeight ?? estimatedHeight)])
        .sheet(isPresented: $editing) {
            NewScheduleView(initialDraft: draft).environmentObject(model)
        }
        .task {
            // Let the card settle first; cancelled automatically if it is dismissed sooner.
            guard requestsReview else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, !editing else { return }
            requestReview()
            onReviewRequested()
        }
    }

    private var summary: some View {
        VStack(spacing: 0) {
            if !wasEmergency {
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
                .padding(.bottom, 24)

            if let draft, !model.scheduleStorageUnavailable,
               !model.schedules.contains(where: { $0.modeId == draft.modeId && $0.isUpcoming(at: Date()) }) {
                Text("Same time tomorrow?")
                    .font(.title2.weight(.semibold))
                    .onAppear {
                        guard !recordedScheduleOffer else { return }
                        recordedScheduleOffer = true
                        Analytics.capture("schedule_prompt_shown")
                    }
                Text(draft.date, style: .time)
                    .font(.subheadline)
                    .foregroundStyle(Color(white: 0.8))
                    .padding(.top, 4)
                Button("Create schedule") { editing = true }
                    .buttonStyle(JNPrimaryButton())
                    .padding(.top, 20)
                Button(action: onDone) {
                    Text("Done")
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
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .padding(.top, 32)
    }
}
