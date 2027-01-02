    //
    //  NFCViewModel.swift
    //
    import UIKit
    import Foundation
    import CoreNFC
    import SwiftUI
    import Combine
    import FamilyControls
    import ManagedSettings
    import ActivityKit
    import OSLog

    // Rename our alert enum to UnifiedAlert to avoid conflicts.
    enum UnifiedAlert: Identifiable {
        case error(AlertItem)

        var id: String {
            switch self {
            case .error(let alertItem):
                return "error_\(alertItem.id.uuidString)"
            }
        }
    }

    enum ScanningPurpose {
        case activation
        case sessionToggle
    }

    enum DotLevel: Int, Codable {
        case empty
        case light
        case medium
        case dense
    }

    struct DaySummary: Identifiable, Hashable {
        var id: Date { date }
        let date: Date
        let totalFocus: TimeInterval
        let dotLevel: DotLevel
        let sessions: [Session]
    }

    struct NFCInstallationStateProvider {
        let isActivated: () -> Bool
        let emergencyUnzapCount: () -> Int

        static let live = NFCInstallationStateProvider(
            isActivated: {
                if let shared = JNShared.suite.object(forKey: SharedKeys.activationKey) as? Bool,
                   shared {
                    return true
                }
                return UserDefaults.standard.bool(forKey: SharedKeys.activationKey)
            },
            emergencyUnzapCount: {
                UserDefaults.standard.object(forKey: SharedKeys.emergencyUnzapKey) as? Int ?? 5
            }
        )
    }

    struct SessionLiveActivityHandle {
        let id: String
        let activity: Activity<SessionAttributes>?
        let state: SessionAttributes.ContentState
        let endImmediately: (_ finalState: SessionAttributes.ContentState?) async -> Void

        func matches(start: Date) -> Bool {
            state.endedAt == nil && abs(state.startDate.timeIntervalSince(start)) < 0.001
        }

        static func live(_ activity: Activity<SessionAttributes>) -> SessionLiveActivityHandle {
            SessionLiveActivityHandle(
                id: activity.id,
                activity: activity,
                state: activity.content.state,
                endImmediately: { finalState in
                    // Mirrored surfaces may receive the content before the dismissal.
                    // Silent cleanup (duplicates, cancelled requests, account deletion)
                    // must not announce a completed session.
                    let final = finalState.map { ActivityContent(state: $0, staleDate: nil) }
                    if let final {
                        await activity.update(final)
                    }
                    await activity.end(final, dismissalPolicy: .immediate)
                }
            )
        }
    }

    struct SessionLiveActivityClient {
        let areActivitiesEnabled: () -> Bool
        let existingActivities: () -> [SessionLiveActivityHandle]
        let request: (
            _ attributes: SessionAttributes,
            _ content: ActivityContent<SessionAttributes.ContentState>
        ) async throws -> SessionLiveActivityHandle

        static let live = SessionLiveActivityClient(
            areActivitiesEnabled: {
                ActivityAuthorizationInfo().areActivitiesEnabled
            },
            existingActivities: {
                Activity<SessionAttributes>.activities.map(SessionLiveActivityHandle.live)
            },
            request: { attributes, content in
                let activity = try Activity<SessionAttributes>.request(
                    attributes: attributes,
                    content: content
                )
                return SessionLiveActivityHandle.live(activity)
            }
        )
    }

    class NFCViewModel: NSObject, ObservableObject, @preconcurrency NFCTagReaderSessionDelegate {

        @Published var sessionHistory: [Session] = []
        @Published var isAppsBlocked: Bool = false {
            didSet { if isAppsBlocked { pendingRoutineID = nil } }
        }
        @Published var elapsedTime: TimeInterval = 0
        @Published var isActivated: Bool = false
        @Published var activeAlert: UnifiedAlert?  // Unified alert state
        @Published var isHydrated: Bool = false
        @Published var lastLocalModeChangeAt: Date?
        @Published var pendingDisableScheduleId: UUID? = nil

        // Guard to avoid saving while restoring from disk
        private var isRestoring: Bool = false

        @Published var modes: [Mode] = [] {
            didSet { if !isRestoring { saveModes() } }
        }
        @Published var selectedMode: Mode? {
            didSet { if !isRestoring { saveSelectedMode() } }
        }
        // Emergency Unzap tokens
        @Published var emergencyUnzapCount: Int {
            didSet { UserDefaults.standard.set(emergencyUnzapCount, forKey: SharedKeys.emergencyUnzapKey) }
        }
        /// True only between an Emergency Unzap and the completion screen reading it, so an
        /// emergency stop never counts toward or triggers the App Store review request.
        private(set) var lastStopWasEmergency = false

        func consumeLastStopWasEmergency() -> Bool {
            defer { lastStopWasEmergency = false }
            return lastStopWasEmergency
        }

        // Previously sold Zaps remain valid for initial activation and session controls.
        private let authorizedTagPayloads: Set<String> = [
            "tschoni",
            "Tschoni",
            "ZAP-123456",
        ]

        private var elapsedTimer: AnyCancellable?
        @Published private var session: NFCTagReaderSession?
        var store = ManagedSettingsStore()
        private var sessionStartDate: Date?
        // A restored session can be blocked even if its clock could not be recovered.
        var hasSessionClock: Bool { sessionStartDate != nil }

        var scanningZap: Bool { session != nil }

        #if ECHO_ENABLED

        /// Both the app and the schedule extension must agree before Echo can open.
        func echoIdentity(accountID: UUID?, defaults: UserDefaults = JNShared.suite) -> EchoIdentity? {
            guard let accountID, isAppsBlocked, let sessionStartDate,
                  defaults.bool(forKey: SharedKeys.isAppsBlockedKey),
                  !defaults.bool(forKey: SharedKeys.accountDeletionQuiescenceKey),
                  let start = defaults.object(forKey: SharedKeys.sessionStartKey) as? Date,
                  start <= Date(), abs(start.timeIntervalSince(sessionStartDate)) < 0.001 else { return nil }
            return EchoIdentity(accountID: accountID, start: sessionStartDate)
        }

        // A schedule can stop and restart in the same mode between two app reads.
        var hasReplacementStart: Bool {
            guard let sessionStartDate,
                  let start = sharedDefaults.object(forKey: SharedKeys.sessionStartKey) as? Date,
                  start <= Date() else { return false }
            return abs(start.timeIntervalSince(sessionStartDate)) >= 0.001
        }
        #endif
        private var isReadingTag = false
        private let baseStore: ScheduleStore
        private var local: UserDefaults { baseStore.legacyDefaults }
        private var workspace: FocusWorkspace?
        private var hasResolvedAccount = false
        private var canUseSetup: Bool { !hasResolvedAccount || workspace != nil }
        private func setupKey(_ key: String) -> String { workspace?.key(key) ?? key }
        private var selectedModeKey: String { setupKey("selectedModeID") }
        private var scheduleStore: ScheduleStore {
            guard let workspace else { return baseStore }
            return ScheduleStore(sharedDefaults: baseStore.sharedDefaults, legacyDefaults: local,
                                 storageKey: workspace.key(SharedKeys.allSchedulesKey))
        }
        @Published private(set) var historyOwner: UUID?

        @MainActor func selectHistoryOwner(_ owner: UUID?) {
            guard !hasResolvedAccount || owner != historyOwner else { return }
            pendingRoutineID = nil
            if hasResolvedAccount {
                session?.invalidate()
                session = nil
                scanningPurpose = nil
                isReadingTag = false
                endLiveActivity()
                elapsedTimer = nil
                sessionStartDate = nil
                isAppsBlocked = false
                elapsedTime = 0
                currentSessionId = nil
                scannedStopID = nil
                lastStopWasEmergency = false
                activeAlert = nil
                pendingDisableScheduleId = nil
                lastLocalModeChangeAt = nil
            }
            hasResolvedAccount = true
            workspace = owner.map(FocusWorkspace.init(owner:))
            isRestoring = true
            modes = []
            selectedMode = nil
            savedSchedules = []
            scheduleStorageUnavailable = false
            sessionHistory = []
            if let owner {
                do { sessionHistory = try SessionHistoryStore(defaults: local, owner: owner).load() }
                catch { logger.error("Could not read the saved focus sessions.") }
                if isHydrated { loadAccountSetup() }
            }
            isRestoring = false
            historyOwner = owner
        }

        var scanningPurpose: ScanningPurpose? {
            didSet {
                if scanningPurpose == .sessionToggle {
                    scanTarget = isAppsBlocked
                        ? .stop(scanStartDate, mode: selectedMode?.id, session: currentSessionId)
                        : selectedMode.map { .start($0.id) }
                } else {
                    scanTarget = nil
                }
            }
        }
        private var scanTarget: ZapScanTarget?

        // A damaged clock may leave a running session without a local timer.
        // Preserve the stored timestamp as its identity so Unzap still works.
        private var scanStartDate: Date? {
            sessionStartDate ?? (sharedDefaults.object(forKey: SharedKeys.sessionStartKey) as? Date)
        }

        private func matchesScanTarget(_ target: ZapScanTarget) -> Bool {
            let defaults = sharedDefaults
            return !defaults.bool(forKey: SharedKeys.accountDeletionQuiescenceKey) && target.matches(
                blocked: isAppsBlocked, sharedBlocked: defaults.bool(forKey: SharedKeys.isAppsBlockedKey),
                modeID: selectedMode?.id, started: scanStartDate,
                sharedStart: defaults.object(forKey: SharedKeys.sessionStartKey) as? Date,
                sessionID: currentSessionId, sharedSessionID: defaults.string(forKey: activeSessionIdKey)
            )
        }

        private let logger = Logger(subsystem: "com.stilltschoni.justnoiseradioapp", category: "NFCViewModel")
        @Published var liveActivity: Activity<SessionAttributes>?
        private(set) var currentLiveActivityHandleID: String?
        private var currentLiveActivityHandle: SessionLiveActivityHandle?
        private var liveActivityCreationTask: Task<Void, Never>?
        private var endingLiveActivityIDs = Set<String>()
        private var liveActivityGeneration: UInt64 = 0
        private var isLiveActivityAccountBoundaryQuiesced = false

        private let installationStateProvider: NFCInstallationStateProvider
        private let liveActivityClient: SessionLiveActivityClient

        private var sharedDefaults: UserDefaults { JNShared.suite }

        // Stable PostHog correlation ID for focus start/end, persisted across relaunch.
        private(set) var currentSessionId: String?
        private var scannedStopID: String?
        private var pendingRoutineID: UUID?

        /// Recovery can release a previous login's shields without attaching its session to a new login.
        @MainActor private func activeHistoryOwner(in shared: UserDefaults) -> UUID? {
            guard let historyOwner, !isLiveActivityAccountBoundaryQuiesced,
                  shared.string(forKey: FocusWorkspace.runtimeOwnerKey) == historyOwner.uuidString,
                  !shared.bool(forKey: SharedKeys.accountDeletionQuiescenceKey) else { return nil }
            return historyOwner
        }

        /// A restored history or an unrelated transition back to Home must never trigger an offer.
        @MainActor func consumeRoutineCandidate() -> Session? {
            defer { pendingRoutineID = nil }
            let shared = baseStore.sharedDefaults
            guard let pendingRoutineID, !isAppsBlocked, !scheduleStorageUnavailable,
                  activeHistoryOwner(in: shared) != nil,
                  !shared.bool(forKey: SharedKeys.isAppsBlockedKey),
                  let session = sessionHistory.last, session.id == pendingRoutineID,
                  session.duration >= RoutineSuggestion.minimumDuration,
                  session.duration < RoutineSuggestion.maximumDuration else { return nil }
            return session
        }

        func consumeScannedStopID() -> String? {
            defer { scannedStopID = nil }
            return scannedStopID
        }

        // The schedule extension can start blocking without a manual Zap scan.
        var hasManualSession: Bool { currentSessionId != nil }
        private let activeSessionIdKey = SharedKeys.activeSessionIdKey

        // MARK: - Init
        override init() {
            let installationStateProvider = NFCInstallationStateProvider.live
            self.installationStateProvider = installationStateProvider
            liveActivityClient = .live
            baseStore = ScheduleStore()
            emergencyUnzapCount = installationStateProvider.emergencyUnzapCount()
            super.init()
            // ⛔️ Do NOT load account data here — wait for protected data.
        }

        init(
            installationStateProvider: NFCInstallationStateProvider,
            liveActivityClient: SessionLiveActivityClient,
            scheduleStore: ScheduleStore = ScheduleStore()
        ) {
            self.installationStateProvider = installationStateProvider
            self.liveActivityClient = liveActivityClient
            self.baseStore = scheduleStore
            emergencyUnzapCount = installationStateProvider.emergencyUnzapCount()
            super.init()
            // Testable cold-start path; account data remains unhydrated until explicitly asked.
        }

        /// Entry point called by the App on first scene .task
        func hydrateOnLaunch() {
            if !(UIApplication.shared.isProtectedDataAvailable) {
                logger.warning("Protected data not available yet. Waiting for unlock…")
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(_protectedDataReady),
                    name: UIApplication.protectedDataDidBecomeAvailableNotification,
                    object: nil
                )
                return
            }
            _performHydration()
        }

        @MainActor
        func quiesceForAccountDeletion() {
            isLiveActivityAccountBoundaryQuiesced = true
            pendingRoutineID = nil
            invalidatePendingLiveActivityCreation()

            session?.invalidate()
            session = nil
            scanningPurpose = nil
            isReadingTag = false

            elapsedTimer = nil
            sessionStartDate = nil
            currentSessionId = nil
            scannedStopID = nil
            elapsedTime = 0
            isAppsBlocked = false

            NotificationCenter.default.removeObserver(
                self,
                name: UIApplication.protectedDataDidBecomeAvailableNotification,
                object: nil
            )
        }

        @MainActor
        func resetInMemoryStateForAccountDeletion() {
            quiesceForAccountDeletion()

            // These values belong to the installation, not the deleted account. Read only
            // this narrow provider so a cold cleanup retry does not hydrate account data.
            isActivated = installationStateProvider.isActivated()
            emergencyUnzapCount = installationStateProvider.emergencyUnzapCount()

            isRestoring = true
            modes = []
            selectedMode = modes.first
            isRestoring = false

            // The account cleaner removes both defaults keys. Do not recreate them.
            savedSchedules = []
            scheduleStorageUnavailable = false

            sessionHistory = []
            workspace = nil
            hasResolvedAccount = true
            historyOwner = nil
            pendingDisableScheduleId = nil
            lastLocalModeChangeAt = nil
            activeAlert = nil
            isHydrated = true
        }

        @MainActor
        func resumeAfterAccountSignIn() {
            isLiveActivityAccountBoundaryQuiesced = false
            if workspace != nil { rebalanceSchedules() }
        }

        @objc private func _protectedDataReady() {
            NotificationCenter.default.removeObserver(self, name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
            _performHydration()
        }

        private func loadAccountSetup() {
            loadModes()              // load modes (don’t auto-pick here)
            loadSchedules()
            removeUnusedLegacyPresets()
            loadSelectedMode()       // restore last user choice if possible
            // Resolve legacy name-based selection before replacing a generated replay name.
            if !StrictMode.sessionRunning(in: sharedDefaults, local: isAppsBlocked),
               let rename = FirstFocusSetup.legacyReviewRename(in: modes) {
                modes[rename.index].name = rename.name
                saveModes()
                if selectedMode?.id == modes[rename.index].id {
                    selectedMode = modes[rename.index]
                    saveSelectedMode()
                }
            }

        }

        private func _performHydration() {
            isRestoring = true
            loadActivationStatus()
            if canUseSetup { loadAccountSetup() }
            loadActiveSessionIdIfAny()

            isRestoring = false      // from now on, saves are allowed

            // Mirror last known state
            Task { @MainActor in
                self.restoreBlockingState()
            }

            // Sticky activation — never regress after real activation
            if !isActivated {
                if let shared = sharedDefaults.object(forKey: SharedKeys.activationKey) as? Bool, shared {
                    isActivated = true
                } else if UserDefaults.standard.bool(forKey: SharedKeys.activationKey) {
                    isActivated = true
                }
                if isActivated { saveActivationStatus() }
            }

            isHydrated = true
            logger.info("Hydration completed. UI may proceed.")

            reconcileLiveActivityWithState()
        }

        private func reconcileLiveActivityWithState() {
            Task { @MainActor in
                let isRunning = JNShared.suite.bool(forKey: SharedKeys.isAppsBlockedKey)

                if isRunning {
                    if let modeIdString = JNShared.suite.string(forKey: SharedKeys.activeModeIdKey),
                       let modeId = UUID(uuidString: modeIdString),
                       let restoredMode = self.modes.first(where: { $0.id == modeId }),
                       self.selectedMode?.id != restoredMode.id {
                        self.selectedMode = restoredMode
                    }

                    startLiveActivity()
                } else {
                    endLiveActivity()
                }
            }
        }

        // MARK: - Activation
        func loadActivationStatus() {
            if let shared = sharedDefaults.object(forKey: SharedKeys.activationKey) as? Bool, shared {
                isActivated = true
            } else if UserDefaults.standard.bool(forKey: SharedKeys.activationKey) {
                isActivated = true
            }
        }

        func saveActivationStatus() {
            UserDefaults.standard.set(isActivated, forKey: SharedKeys.activationKey)
            sharedDefaults.set(isActivated, forKey: SharedKeys.activationKey)
            sharedDefaults.synchronize()
        }

        // MARK: - Emergency Unzap
        @MainActor func beginEmergencyChallenge() -> EmergencyChallenge {
            EmergencyChallenge(start: sessionStartDate)
        }

        @MainActor func useEmergencyUnzap(challenge: EmergencyChallenge? = nil) {
            guard isAppsBlocked else {
                setError(.unknown(description: "No active focus session to unlock."))
                return
            }
            if let challenge {
                guard emergencyUnzapCount <= 0, challenge.complete,
                      challenge.start == sessionStartDate else { return }
            } else {
                guard emergencyUnzapCount > 0 else { return }
                emergencyUnzapCount -= 1
            }
            lastStopWasEmergency = true
            unblockApplications()
        }

        // MARK: - Restore state
        @MainActor func restoreBlockingState(from sharedDefaults: UserDefaults = JNShared.suite) {
            guard sharedDefaults.bool(forKey: SharedKeys.isAppsBlockedKey) else { return }

            // Make recovery available even if a damaged or future clock
            // prevents timer adoption. A preferred idle mode must not replace
            // the running schedule's selected mode.
            if !isAppsBlocked { isAppsBlocked = true }
            if let modeIdString = sharedDefaults.string(forKey: SharedKeys.activeModeIdKey),
               let modeID = UUID(uuidString: modeIdString),
               let activeMode = modes.first(where: { $0.id == modeID }),
               selectedMode?.id != modeID {
                selectedMode = activeMode
            }
            // A replacement session may have a different ID, or none for a schedule.
            loadActiveSessionIdIfAny(from: sharedDefaults)
            if let start = sharedDefaults.object(forKey: SharedKeys.sessionStartKey) as? Date,
               start <= Date().addingTimeInterval(2) {
                if start != sessionStartDate { startTimer(using: start) }
            } else {
                elapsedTimer = nil
                sessionStartDate = nil
                elapsedTime = 0
                logger.warning("Active session has no valid start date. Keeping Unzap available.")
            }
        }

        // MARK: - NFC
        #if JN_FIRST_SESSION_REVIEW
        private(set) var isPairingReview = false

        /// A separate reader starts unpaired and never hydrates the installed account.
        static func pairingReview() -> NFCViewModel {
            let reader = NFCViewModel(
                installationStateProvider: .init(isActivated: { false }, emergencyUnzapCount: { 0 }),
                liveActivityClient: .live
            )
            reader.isPairingReview = true
            return reader
        }

        @MainActor func cancelPairingReview() {
            guard isPairingReview else { return }
            let reader = session
            session = nil
            scanningPurpose = nil
            reader?.invalidate()
        }
        #endif

        @MainActor
        func startScanning(purpose: ScanningPurpose) {
            #if JN_FIRST_SESSION_REVIEW
            guard !isPairingReview || purpose == .activation else { return }
            #endif
            if purpose == .sessionToggle, isAppsBlocked, let start = sessionStartDate {
                let elapsed = Date().timeIntervalSince(start)
                if !AccidentalStopGuard.allowsStop(elapsedSeconds: elapsed) {
                    let gen = UINotificationFeedbackGenerator()
                    gen.notificationOccurred(.warning)

                    let alertItem = AlertItem(
                        title: Text("Session just started"),
                        message: Text("You can end a session three seconds after it starts."),
                        dismissAction: { self.activeAlert = nil }
                    )
                    DispatchQueue.main.async { self.activeAlert = UnifiedAlert.error(alertItem) }
                    logger.warning("Blocked early exit in startScanning: elapsed=\(elapsed)s")
                    return
                }
            }

            if session != nil {
                logger.warning("NFC session already active, ignoring new request.")
                return
            }

            switch purpose {
            case .activation:
                guard !isActivated else { setError(.alreadyActivated); return }
            case .sessionToggle:
                guard isActivated else { setError(.unauthorizedNFCTag); return }
                if !isAppsBlocked {
                    guard let mode = selectedMode else { setError(.invalidModeSelection); return }
                    guard mode.selectedApps.hasBlockingTargets else { setError(.invalidModeSelection); return }
                }
            }

            guard NFCTagReaderSession.readingAvailable,
                  let reader = NFCTagReaderSession(pollingOption: .iso14443, delegate: self, queue: .main)
            else { setError(.nfcNotAvailable); return }

            session = reader
            scanningPurpose = purpose
            isReadingTag = false
            switch purpose {
            case .activation:
                reader.alertMessage = "Hold your phone against your Zap to connect it."
            case .sessionToggle:
                reader.alertMessage = "Hold the top edge of your iPhone against your Zap."
            }
            reader.begin()
        }

        func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

        @MainActor func tagReaderSession(_ reader: NFCTagReaderSession, didInvalidateWithError error: Error) {
            // The delegate queue is main. An old callback must never clear a newer scan.
            guard session === reader else { return }
            let failedTarget = scanTarget
            session = nil
            scanningPurpose = nil
            if ZapScanHelp.shouldReportInvalidation(error) {
                setError(.nfcSessionFailed(description: "NFC reader session ended."), failedTarget: failedTarget)
            }
        }

        @MainActor func tagReaderSession(_ reader: NFCTagReaderSession, didDetect tags: [NFCTag]) {
            guard session === reader, !isReadingTag else { return }
            guard tags.count == 1, let tag = tags.first, case .miFare(let chip) = tag else {
                rejectScan(reader, error: .invalidNFCTag)
                return
            }
            isReadingTag = true
            Task { @MainActor in
                do {
                    try await reader.connect(to: tag)
                    guard session === reader else { return }
                    let message = try await chip.readNDEF()
                    guard session === reader, let purpose = scanningPurpose else { return }
                    let records = message.records.map { record in
                        ZapNDEFRecordInput(
                            typeNameFormat: record.typeNameFormat == .nfcWellKnown ? .wellKnown : .unsupported,
                            type: record.type,
                            payload: record.payload
                        )
                    }
                    guard ZapScanAuthorization.accepts(
                        records: records, uid: chip.identifier, issuer: RegisteredZap.bundled,
                        purpose: purpose, isActivated: isActivated,
                        legacyLabels: authorizedTagPayloads
                    ) else {
                        rejectScan(reader, error: .unauthorizedNFCTag)
                        return
                    }
                    session = nil
                    if purpose == .sessionToggle, scanTarget.map(matchesScanTarget) != true {
                        scanningPurpose = nil
                        reader.invalidate(errorMessage: "Your session changed. Check Home before scanning again.")
                        if !sharedDefaults.bool(forKey: SharedKeys.accountDeletionQuiescenceKey) {
                            await foregroundResync()
                        }
                        return
                    }
                    reader.invalidate()
                    handleAcceptedZapRead()
                    scanningPurpose = nil
                } catch {
                    guard session === reader else { return }
                    rejectScan(reader, error: .nfcSessionFailed(description: "Zap could not be read."))
                }
            }
        }

        @MainActor private func rejectScan(_ reader: NFCTagReaderSession, error: AppError) {
            let failedTarget = scanTarget
            session = nil
            scanningPurpose = nil
            reader.invalidate(errorMessage: error.errorDescription ?? "Please try again.")
            setError(error, failedTarget: failedTarget)
        }

        @MainActor private func handleAcceptedZapRead() {
            switch scanningPurpose {
            case .activation:
                isActivated = true
                #if JN_FIRST_SESSION_REVIEW
                // A verified read advances only the temporary reader's UI.
                if isPairingReview { return }
                #endif
                saveActivationStatus()
                Analytics.capture("activation_successful", props: [
                    "timestamp": Date().timeIntervalSince1970
                ])
            case .sessionToggle:
                toggleAppBlocking()
            case .none:
                setError(.unknown(description: "Unknown scan purpose."))
            }
        }

        @MainActor func toggleAppBlocking() {
            // Never reinterpret a Start read as Stop if a schedule fired while scanning.
            if scanningPurpose == .sessionToggle {
                guard let scanTarget, matchesScanTarget(scanTarget) else { return }
            }
            if isAppsBlocked {
                if let startDate = sessionStartDate {
                    let elapsed = Date().timeIntervalSince(startDate)
                    if !AccidentalStopGuard.allowsStop(elapsedSeconds: elapsed) {
                        let gen = UINotificationFeedbackGenerator()
                        gen.notificationOccurred(.warning)
                        let alertItem = AlertItem(
                            title: Text("Session just started"),
                            message: Text("You can end a session three seconds after it starts."),
                            dismissAction: { self.activeAlert = nil }
                        )
                        DispatchQueue.main.async { self.activeAlert = UnifiedAlert.error(alertItem) }
                        logger.warning("Blocked early exit in toggleAppBlocking: elapsed=\(elapsed)s")
                        return
                    }
                }
                let stoppedID = currentSessionId
                unblockApplications()
                if !isAppsBlocked { scannedStopID = stoppedID }
            } else {
                // The reader's target is cleared as soon as this callback returns.
                guard let target = scanTarget else { return }
                Task {
                    do {
                        try await ensureAuthorizationAndSelection()
                        guard matchesScanTarget(target) else { return }
                        blockApplications()
                    } catch {
                        guard matchesScanTarget(target) else { return }
                        setError(.unknown(description: error.localizedDescription))
                    }
                }
            }
        }

        // MARK: - Start/Stop (manual start still allowed)
        @MainActor func blockApplications() {
            guard let mode = selectedMode else { setError(.invalidModeSelection); return }
            guard mode.selectedApps.hasBlockingTargets else { setError(.invalidModeSelection); return }

            let defaults = sharedDefaults
            let now = Date()
            let sid = UUID().uuidString
            let started = FocusSessionTransition.coordinated(in: defaults) {
                guard FocusSessionTransition.canStart(in: defaults, local: isAppsBlocked) else { return false }
                defaults.set(now, forKey: SharedKeys.sessionStartKey)
                defaults.set(mode.id.uuidString, forKey: SharedKeys.activeModeIdKey)
                defaults.set("app", forKey: SharedKeys.shieldOwnerKey)
                defaults.set(sid, forKey: activeSessionIdKey)
                defaults.set(true, forKey: SharedKeys.isAppsBlockedKey)
                defaults.synchronize()

                store.application.denyAppRemoval = StrictMode.removalRestriction(in: defaults)
                store.shield.applications = mode.selectedApps.applicationTokens
                store.shield.applicationCategories = .specific(mode.selectedApps.categoryTokens, except: [])
                store.shield.webDomains = mode.selectedApps.webDomainTokens
                store.shield.webDomainCategories = .specific(mode.selectedApps.categoryTokens, except: [])
                return true
            }
            guard started else {
                restoreBlockingState(from: defaults)
                return
            }
            lastStopWasEmergency = false
            scannedStopID = nil
            startTimer(using: now)
            currentSessionId = sid
            isAppsBlocked = true
            startLiveActivity()

            Analytics.capture("focus_session_started", props: [
                "timestamp": Date().timeIntervalSince1970,
                "session_id": sid,
                "mode": mode.name
            ])

            logger.info("Blocking applied. Start: \(self.sessionStartDate!), mode: \(mode.name)")
        }

        @MainActor func unblockApplications() {
            let sid = currentSessionId ?? UUID().uuidString
            let defaults = sharedDefaults
            let stopped = FocusSessionTransition.coordinated(in: defaults) { () -> Session? in
                // Check under the monitor's lock before touching the running session.
                if !lastStopWasEmergency, let scanTarget, !matchesScanTarget(scanTarget) { return nil }
                let completed = completedSession(in: defaults, at: Date(), emergency: lastStopWasEmergency)
                store.application.denyAppRemoval = nil
                store.shield.applications = nil
                store.shield.applicationCategories = nil
                store.shield.webDomains = nil
                store.shield.webDomainCategories = nil

                defaults.set(false, forKey: SharedKeys.isAppsBlockedKey)
                defaults.removeObject(forKey: SharedKeys.sessionStartKey)
                defaults.removeObject(forKey: SharedKeys.shieldOwnerKey)
                defaults.removeObject(forKey: activeSessionIdKey)
                // A manual session borrowed the armed mode's ID. Restore it
                // alongside the unchanged armed selection until rebalancing.
                let armed = defaults.string(forKey: SharedKeys.activeScheduleIdKey)
                let upcoming = schedules.first { $0.id.uuidString == armed && $0.isEnabled }
                defaults.set(upcoming?.modeId.uuidString, forKey: SharedKeys.activeModeIdKey)
                return completed
            }
            guard let completed = stopped else { return }
            if canUseSetup {
                Analytics.capture("focus_session_ended", props: [
                    "timestamp": Date().timeIntervalSince1970,
                    "session_id": sid,
                    "duration_sec": Int(completed.duration),
                    "mode": completed.modeName ?? "unknown"
                ])
            }
            // Only a fired marker proves that a one-off schedule ran.
            // activeScheduleIdKey can also point to a future alarm.
            consumeScheduleFireMarkers()
            stopTimerAndSaveSession(completed)
            isAppsBlocked = false
            endLiveActivity(completedSession: completed)
            currentSessionId = nil

            if let sm = selectedMode {
                JNShared.suite.set(sm.id.uuidString, forKey: SharedKeys.preferredModeIdKey)
                JNShared.suite.synchronize()
            }

            if !scheduleStorageUnavailable, let pendingId = pendingDisableScheduleId,
               let idx = schedules.firstIndex(where: { $0.id == pendingId }) {
                if schedules[idx].isEnabled {
                    schedules[idx].isEnabled = false
                    if !scheduleStorageUnavailable { DeviceActivityBridge.stop(scheduleId: pendingId) }
                }
                if !scheduleStorageUnavailable { pendingDisableScheduleId = nil }
            }

            rebalanceSchedules()
            logger.info("All apps, categories, and web domains unblocked.")
        }

        // MARK: - Timer
        @MainActor private func startTimer(using start: Date) {
            sessionStartDate = start
            updateElapsedTime()
            // The original start date is authoritative across launch and foreground recovery.
            // Replacing the subscription cancels the previous timer.
            elapsedTimer = Timer.publish(every: 1, on: .main, in: .common)
                .autoconnect()
                .sink { [weak self] _ in self?.updateElapsedTime() }
        }

        @MainActor private func updateElapsedTime() {
            if let startDate = sessionStartDate {
                self.elapsedTime = max(0, Date().timeIntervalSince(startDate))
            } else {
                self.elapsedTime = 0
            }
        }

        /// Snapshot before clearing the shared start and restoring any armed schedule's mode.
        /// An adopted scheduled session can also have the app as its shield owner.
        @MainActor func completedSession(in shared: UserDefaults, at end: Date, emergency: Bool) -> Session {
            let start = sessionStartDate ?? end
            let activeID = shared.string(forKey: SharedKeys.activeModeIdKey).flatMap(UUID.init(uuidString:))
            let modeID = activeID == selectedMode?.id ? activeID : nil
            let eligible: Bool
            if let modeID, let id = currentSessionId, activeHistoryOwner(in: shared) != nil,
               UUID(uuidString: id) != nil, isAppsBlocked, !emergency,
               shared.bool(forKey: SharedKeys.isAppsBlockedKey),
               shared.string(forKey: activeSessionIdKey) == id,
               let sessionStartDate, sessionStartDate < end,
               shared.object(forKey: SharedKeys.sessionStartKey) as? Date == sessionStartDate,
               modes.contains(where: { $0.id == modeID }) {
                let applied = shared.integer(forKey: SharedKeys.lastApplyEpochKey)
                eligible = !FirstFocusSetup.isReviewMode(selectedMode)
                    && local.string(forKey: setupKey(FirstZapSession.key)) != id
                    && shared.string(forKey: SharedKeys.shieldOwnerKey) != "ext"
                    && (applied == 0 || Double(applied) != floor(start.timeIntervalSince1970))
            } else {
                eligible = false
            }
            return Session(startDate: start, duration: max(0, end.timeIntervalSince(start)),
                           modeName: selectedMode?.name, modeID: modeID, eligibleForRoutine: eligible)
        }

        @MainActor func stopTimerAndSaveSession(_ completed: Session) {
            elapsedTimer = nil
            elapsedTime = completed.duration
            sessionStartDate = nil
            pendingRoutineID = nil
            guard let owner = activeHistoryOwner(in: baseStore.sharedDefaults) else { return }
            do {
                try SessionHistoryStore(defaults: local, owner: owner).append(completed)
                sessionHistory.append(completed)
                if completed.eligibleForRoutine == true { pendingRoutineID = completed.id }
                logger.info("Timer stopped. Session saved.")
            } catch {
                // Keep the existing in-memory Timeline behavior without using an unsaved row.
                sessionHistory.append(Session(id: completed.id, startDate: completed.startDate,
                                              duration: completed.duration, modeName: completed.modeName))
                logger.error("Timer stopped. Could not save the focus session.")
            }
        }

        @Published private var savedSchedules: [Schedule] = []
        @Published private(set) var scheduleStorageUnavailable = false

        @MainActor var scheduleEditorOwner: UUID? {
            let shared = baseStore.sharedDefaults
            guard !scheduleStorageUnavailable, !scanningZap,
                  FocusSessionTransition.canStart(in: shared, local: isAppsBlocked) else { return nil }
            return activeHistoryOwner(in: shared)
        }

        func schedulableMode(id: UUID) -> Mode? {
            modes.first { $0.id == id && $0.selectedApps.hasBlockingTargets }
        }

        // Toggles and fire markers mutate array elements directly. Only publish a change
        // after persistence succeeds. Loading and account cleanup bypass this setter.
        var schedules: [Schedule] {
            get { savedSchedules }
            set {
                if persistSchedules(newValue) { rebalanceSchedules() }
            }
        }

        func loadSchedules() {
            guard canUseSetup else { return }
            guard let loaded = scheduleStore.load() else {
                scheduleStorageUnavailable = true
                return
            }
            savedSchedules = loaded
            scheduleStorageUnavailable = false
            rebalanceSchedules()
        }

        private func persistSchedules(_ changes: [Schedule]) -> Bool {
            guard canUseSetup, !scheduleStorageUnavailable else { return false }
            guard scheduleStore.save(changes, replacing: savedSchedules) else {
                scheduleStorageUnavailable = true
                return false
            }
            savedSchedules = changes
            return true
        }

        private func rebalanceSchedules() {
            guard canUseSetup, !scheduleStorageUnavailable else { return }
            // Resume only after the authenticated container opens the monitor gate.
            guard !(hasResolvedAccount && isRestoring) else { return }
            DeviceActivityBridge.rebalanceArming(schedules: schedules, allModes: modes, isSessionRunning: isAppsBlocked)
        }

        func deleteSchedule(at offsets: IndexSet) {
            let ids = offsets.compactMap { $0 < schedules.count ? schedules[$0].id : nil }
            deleteSchedules(byIDs: ids)
        }

        func addSchedule(_ schedule: Schedule) {
            schedules.append(schedule)
        }

        func updateSchedule(_ schedule: Schedule) {
            if let idx = schedules.firstIndex(where: { $0.id == schedule.id }) {
                schedules[idx] = schedule
            } else {
                schedules.append(schedule)
            }
        }

        func clearLastFireIfRearming(_ scheduleId: UUID) {
            if let idx = schedules.firstIndex(where: { $0.id == scheduleId }),
               schedules[idx].lastFireDate != nil {
                schedules[idx].lastFireDate = nil
            }
        }

        func deleteSchedules(byIDs ids: [UUID], stop: (UUID) -> Void = DeviceActivityBridge.stop(scheduleId:)) {
            let removed = Set(ids).intersection(schedules.map(\.id))
            guard !removed.isEmpty, persistSchedules(schedules.filter { !removed.contains($0.id) }) else { return }
            defer { rebalanceSchedules() }

            // All schedules share one monitor. Deleting a different mode's row must leave it armed.
            let suite = baseStore.sharedDefaults
            guard let rawID = suite.string(forKey: SharedKeys.activeScheduleIdKey),
                  let activeID = UUID(uuidString: rawID), removed.contains(activeID) else { return }
            let isRunning = suite.bool(forKey: SharedKeys.isAppsBlockedKey)
            if isRunning, suite.string(forKey: SharedKeys.shieldOwnerKey) == "app" {
                pendingDisableScheduleId = activeID
                return
            }
            stop(activeID)
        }

        @MainActor
        func foregroundResync() async {
            let ud = JNShared.suite

            let blocked      = ud.bool(forKey: SharedKeys.isAppsBlockedKey)
            if blocked {
                restoreBlockingState(from: ud)
                if ud.string(forKey: SharedKeys.shieldOwnerKey) == "ext" {
                    ud.set("app", forKey: SharedKeys.shieldOwnerKey)
                }
            } else if isAppsBlocked || sessionStartDate != nil {
                isAppsBlocked = false
                elapsedTimer = nil
                sessionStartDate = nil
                currentSessionId = nil
            }

            if blocked {
                startLiveActivity()
            } else {
                endLiveActivity()
            }

            loadSchedules()
            consumeScheduleFireMarkers()
        }

        @MainActor
        func consumeScheduleFireMarkers(in suite: UserDefaults = JNShared.suite) {
            guard canUseSetup, !scheduleStorageUnavailable else { return }

            guard
                let idStr = suite.string(forKey: SharedKeys.lastFiredScheduleIdKey),
                let firedId = UUID(uuidString: idStr)
            else {
                return
            }

            let firedEpoch = suite.integer(forKey: SharedKeys.lastFiredEpochKey)
            let firedDate = Date(timeIntervalSince1970: TimeInterval(firedEpoch))

            if let idx = schedules.firstIndex(where: { $0.id == firedId }) {
                var s = schedules[idx]
                s.lastFireDate = firedDate

                if s.repeatWeekdays.isEmpty { s.isEnabled = false }
                schedules[idx] = s
                guard !scheduleStorageUnavailable else { return }
                if s.repeatWeekdays.isEmpty { DeviceActivityBridge.stop(scheduleId: s.id) }
            }

            suite.removeObject(forKey: SharedKeys.lastFiredScheduleIdKey)
            suite.removeObject(forKey: SharedKeys.lastFiredEpochKey)
            suite.synchronize()
        }

        // MARK: - Live Activity
        @MainActor
        func startLiveActivity() {
            guard canUseSetup else { endLiveActivity(); return }
            guard isLiveActivityAccountBoundaryQuiesced == false else { return }
            guard liveActivityClient.areActivitiesEnabled() else { return }
            guard liveActivityCreationTask == nil else { return }

            let existing = liveActivityClient.existingActivities()
            let matching = existing.first { handle in
                guard !endingLiveActivityIDs.contains(handle.id) else { return false }
                guard let sessionStartDate else { return handle.state.endedAt == nil }
                return handle.matches(start: sessionStartDate)
            }
            dismissLiveActivities(existing.filter { $0.id != matching?.id })
            if let matching {
                adoptLiveActivity(matching)
                return
            }

            liveActivityGeneration &+= 1
            let generation = liveActivityGeneration
            let modeIndex = modes.firstIndex { $0.id == selectedMode?.id }
            let attributes = SessionAttributes(
                modeName: selectedMode?.name ?? "JustNoise",
                modeLight: HomeLight.rgb(modeIndex ?? 0)
            )
            let initialContentState = SessionAttributes.ContentState(
                startDate: sessionStartDate ?? Date()
            )
            let content = ActivityContent(state: initialContentState, staleDate: nil)
            let client = liveActivityClient

            liveActivityCreationTask = Task { @MainActor [weak self] in
                guard let self else { return }
                defer {
                    if self.liveActivityGeneration == generation {
                        self.liveActivityCreationTask = nil
                    }
                }

                do {
                    let requested = try await client.request(attributes, content)
                    guard Task.isCancelled == false,
                          self.liveActivityGeneration == generation,
                          self.isLiveActivityAccountBoundaryQuiesced == false else {
                        await requested.endImmediately(nil)
                        return
                    }

                    self.adoptLiveActivity(requested)
                    print("Started Live Activity: \(requested.id)")
                } catch {
                    if Task.isCancelled == false {
                        print("Error starting Live Activity: \(error.localizedDescription)")
                    }
                }
            }
        }

        @MainActor
        func endLiveActivity(completedSession: Session? = nil) {
            invalidatePendingLiveActivityCreation()
            let handles = [currentLiveActivityHandle].compactMap { $0 } + liveActivityClient.existingActivities()
            currentLiveActivityHandle = nil
            currentLiveActivityHandleID = nil
            liveActivity = nil
            dismissLiveActivities(handles, completedSession: completedSession)
        }

        @MainActor
        private func dismissLiveActivities(_ handles: [SessionLiveActivityHandle], completedSession: Session? = nil) {
            // Mark these synchronously. ActivityKit may still list them on a rapid restart.
            let pending = handles.filter { endingLiveActivityIDs.insert($0.id).inserted }
            guard !pending.isEmpty else { return }
            Task {
                for activity in pending {
                    let final = completedSession.flatMap { session -> SessionAttributes.ContentState? in
                        guard activity.matches(start: session.startDate) else { return nil }
                        return activity.state.ending(at: session.startDate.addingTimeInterval(session.duration))
                    }
                    await activity.endImmediately(final)
                    endingLiveActivityIDs.remove(activity.id)
                }
            }
        }

        @MainActor
        func endLiveActivitiesForAccountDeletion() async {
            isLiveActivityAccountBoundaryQuiesced = true
            invalidatePendingLiveActivityCreation()
            let remembered = currentLiveActivityHandle
            let existing = liveActivityClient.existingActivities()
            currentLiveActivityHandle = nil
            currentLiveActivityHandleID = nil
            liveActivity = nil

            if let remembered {
                await remembered.endImmediately(nil)
            }

            for activity in existing where activity.id != remembered?.id {
                await activity.endImmediately(nil)
            }
        }

        @MainActor
        private func adoptLiveActivity(_ handle: SessionLiveActivityHandle) {
            currentLiveActivityHandle = handle
            currentLiveActivityHandleID = handle.id
            liveActivity = handle.activity
        }

        @MainActor
        private func invalidatePendingLiveActivityCreation() {
            liveActivityGeneration &+= 1
            liveActivityCreationTask?.cancel()
            liveActivityCreationTask = nil
        }

        private func loadActiveSessionIdIfAny(from sharedDefaults: UserDefaults = JNShared.suite) {
            currentSessionId = sharedDefaults.string(forKey: activeSessionIdKey).flatMap { $0.isEmpty ? nil : $0 }
        }

        // MARK: - Alerts & Errors
        @MainActor
        func setError(_ error: AppError, failedTarget: ZapScanTarget? = nil) {
            let alertItem: AlertItem
            if let target = failedTarget, let help = ZapScanHelp(error) {
                alertItem = AlertItem(
                    title: Text(help.title), message: Text(help.message),
                    dismissAction: nil,
                    retryScan: { [weak self] in
                        guard let self, !self.scanningZap, self.matchesScanTarget(target) else { return }
                        self.startScanning(purpose: .sessionToggle)
                    }
                )
            } else {
                alertItem = AlertItem(
                    title: Text("Error"),
                    message: Text(error.errorDescription ?? "An unexpected error occurred."),
                    dismissAction: { [weak self] in self?.activeAlert = nil }
                )
            }
            activeAlert = UnifiedAlert.error(alertItem)
            logger.error("Error: \(error.errorDescription ?? "No description")")

            #if JN_FIRST_SESSION_REVIEW
            if isPairingReview { return }
            #endif
            let key = analyticsErrorKey(error)
            Analytics.capture("error_occurred", props: [
                "timestamp": Date().timeIntervalSince1970,
                "error_type": key
            ])
        }

        private func analyticsErrorKey(_ e: AppError) -> String {
            switch e {
            case .nfcSessionFailed:            return "nfc_session_failed"
            case .invalidModeSelection:        return "invalid_mode_selection"
            case .unauthorizedNFCTag:          return "unauthorized_tag"
            case .nfcNotAvailable:             return "nfc_not_available"
            case .alreadyActivated:            return "already_activated"
            case .invalidNFCTag:               return "invalid_nfc_tag"
            case .unknown:                     return "unknown"
            }
        }

        // MARK: - Modes
        func loadModes() {
            guard canUseSetup else { return }
            if let data = local.data(forKey: setupKey("modes")) {
                do {
                    let decoded = try JSONDecoder().decode([Mode].self, from: data)
                    modes = decoded
                    logger.info("Loaded user-created modes from storage.")
                    return
                } catch {
                    logger.error("Failed to decode modes from UserDefaults. Starting without modes. Error: \(error.localizedDescription)")
                }
            }
            modes = [] // First mode is created during onboarding.
        }

        func saveModes() {
            guard canUseSetup else { return }
            if let data = try? JSONEncoder().encode(modes) {
                local.set(data, forKey: setupKey("modes"))
            }
        }

        func saveSelectedMode() {
            guard canUseSetup, let selectedMode else { return }
            local.set(selectedMode.id.uuidString, forKey: selectedModeKey)
            local.set(selectedMode.name, forKey: setupKey("selectedModeName"))

            if !isAppsBlocked && !isRestoring {
                baseStore.sharedDefaults.set(selectedMode.id.uuidString, forKey: SharedKeys.preferredModeIdKey)
                baseStore.sharedDefaults.synchronize()
                lastLocalModeChangeAt = Date()
            }
        }

        var persistedSelection: Mode? {
            guard canUseSetup, let savedID = local.string(forKey: selectedModeKey) else { return nil }
            return modes.first(where: { $0.id.uuidString == savedID })
        }

        func loadSelectedMode() {
            guard canUseSetup else { return }
            if let prefStr = baseStore.sharedDefaults.string(forKey: SharedKeys.preferredModeIdKey),
               let prefId = UUID(uuidString: prefStr),
               let pref = modes.first(where: { $0.id == prefId }) {
                selectedMode = pref
                return
            }
            // 1) Try by persisted UUID
            if let mode = persistedSelection {
                selectedMode = mode
                return
            }
            // 2) Fallback by name
            let savedName = local.string(forKey: setupKey("selectedModeName"))
            if let name = savedName,
               let byName = modes.first(where: { $0.name == name }) {
                selectedMode = byName
                return
            }
            // 3) Last resort: pick the first available
            if selectedMode == nil, let firstMode = modes.first {
                selectedMode = firstMode
            }
            // Persist name for future name-based fallback
            if let sm = selectedMode {
                local.set(sm.name, forKey: setupKey("selectedModeName"))
            }
        }

        var strictModeLocked: Bool {
            StrictMode.locked(in: sharedDefaults, local: isAppsBlocked)
        }

        func selectMode(_ mode: Mode) {
            guard !strictModeLocked else { return }
            selectedMode = mode
        }

        func addMode(_ mode: Mode) {
            guard !strictModeLocked else { return }
            modes.append(mode)
            if selectedMode == nil { selectedMode = mode }
        }

        func updateMode(_ mode: Mode) {
            guard !strictModeLocked else { return }
            if let index = modes.firstIndex(where: { $0.id == mode.id }) {
                modes[index] = mode
                if selectedMode?.id == mode.id && !isAppsBlocked { selectedMode = mode }
                if schedules.contains(where: { $0.isEnabled && $0.modeId == mode.id }) {
                    rebalanceSchedules()
                }
            }
        }

        enum ModeDeletionBlock: Error {
            case active, scheduled
        }

        static func deletionBlock(for id: UUID, activeID: UUID?, schedules: [Schedule]) -> ModeDeletionBlock? {
            if activeID == id { return .active }
            if schedules.contains(where: { $0.modeId == id }) { return .scheduled }
            return nil
        }

        func deletionBlock(for id: UUID) -> ModeDeletionBlock? {
            if strictModeLocked { return .active }
            if scheduleStorageUnavailable { return .scheduled }
            let activeID = sharedDefaults.string(forKey: SharedKeys.activeModeIdKey).flatMap(UUID.init(uuidString:))
            let blocking = isAppsBlocked || sharedDefaults.bool(forKey: SharedKeys.isAppsBlockedKey)
            return Self.deletionBlock(for: id, activeID: blocking ? (activeID ?? selectedMode?.id) : nil, schedules: schedules)
        }

        func deleteMode(id: UUID) throws {
            if let reason = deletionBlock(for: id) { throw reason }
            guard let index = modes.firstIndex(where: { $0.id == id }) else { return }
            modes.remove(at: index)
            if let current = selectedMode, modes.contains(where: { $0.id == current.id }) {
                saveSelectedMode()
            } else if !modes.isEmpty {
                selectedMode = modes[min(index, modes.count - 1)]
            } else {
                selectedMode = nil
                local.removeObject(forKey: selectedModeKey)
                local.removeObject(forKey: setupKey("selectedModeName"))
                sharedDefaults.removeObject(forKey: SharedKeys.preferredModeIdKey)
            }
        }

        private func removeUnusedLegacyPresets() {
            guard !scheduleStorageUnavailable else { return }
            // Preserve customized presets and any mode still referenced by a schedule/session.
            let scheduledIDs = Set(schedules.map(\.modeId))
            let activeID = sharedDefaults.string(forKey: SharedKeys.activeModeIdKey)
                .flatMap(UUID.init(uuidString:))
            let retained = modes.filter {
                !$0.isUnusedLegacyPreset || scheduledIDs.contains($0.id) || $0.id == activeID
            }
            guard retained.count != modes.count else { return }
            modes = retained
            saveModes()
            if let selectedMode, !modes.contains(where: { $0.id == selectedMode.id }) {
                self.selectedMode = nil
            }
        }

        // MARK: - Timeline (read-only local calendar slices)

        func dotLevel(totalSeconds: TimeInterval) -> DotLevel {
            switch PortableHistoryRules.density(totalSeconds: totalSeconds) {
            case .empty: return .empty
            case .light: return .light
            case .medium: return .medium
            case .dense: return .dense
            }
        }

        func generateMonthSummaries(for month: Date, calendar: Calendar = .current) -> [DaySummary] {
            guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
            return summaries(in: interval, calendar: calendar)
        }

        func generateYearSummaries(now: Date = Date(), calendar: Calendar = .current) -> [DaySummary] {
            guard let interval = calendar.dateInterval(of: .year, for: now) else { return [] }
            return summaries(in: interval, calendar: calendar)
        }

        /// Ten minutes qualifies a day. Today's unfinished day never breaks a run.
        func timelineStreak(for month: Date, now: Date = Date(), calendar: Calendar = .current) -> Int {
            let minimum: TimeInterval = 10 * 60
            guard let interval = calendar.dateInterval(of: .month, for: month), interval.start <= now else { return 0 }
            if now >= interval.end {
                var longest = 0
                var run = 0
                for day in generateMonthSummaries(for: month, calendar: calendar) {
                    run = day.totalFocus >= minimum ? run + 1 : 0
                    longest = max(longest, run)
                }
                return longest
            }

            // Follow local calendar days across month and year boundaries. Only request
            // earlier months when the streak actually reaches the first of this one.
            var run = 0
            var cursor = interval.start
            let today = calendar.startOfDay(for: now)
            while true {
                let days = generateMonthSummaries(for: cursor, calendar: calendar)
                for day in days.reversed() where day.date <= today {
                    if day.totalFocus >= minimum {
                        run += 1
                    } else if day.date != today {
                        return run
                    }
                }
                guard let first = days.first,
                      let previous = calendar.date(byAdding: .day, value: -1, to: first.date),
                      previous < cursor else { return run }
                cursor = previous
            }
        }

        private func summaries(in interval: DateInterval, calendar: Calendar) -> [DaySummary] {
            // Preserve each day's original session slices in detail rows. Only the
            // protected total, heatmap and streak combine overlapping intervals.
            var slices: [Date: [Session]] = [:]
            for session in sessionHistory where session.duration.isFinite && session.duration >= 60 {
                var cursor = max(session.startDate, interval.start)
                let end = min(session.startDate.addingTimeInterval(session.duration), interval.end)
                while cursor < end, let day = calendar.dateInterval(of: .day, for: cursor), day.end > cursor {
                    let stop = min(end, day.end)
                    let duration = stop.timeIntervalSince(cursor)
                    if duration >= 60 {
                        slices[day.start, default: []].append(Session(
                            id: session.id, startDate: cursor, duration: duration, modeName: session.modeName
                        ))
                    }
                    cursor = stop
                }
            }

            var days: [DaySummary] = []
            var date = interval.start
            while date < interval.end {
                let sessions = (slices[date] ?? []).sorted { $0.startDate < $1.startDate }
                let total = ProtectedTime.durations(sessions).reduce(0, +)
                days.append(DaySummary(date: date, totalFocus: total, dotLevel: dotLevel(totalSeconds: total),
                                       sessions: sessions))
                guard let next = calendar.dateInterval(of: .day, for: date)?.end, next > date else { break }
                date = next
            }
            return days
        }
    }

    // MARK: - Selection/Auth helpers
    private extension NFCViewModel {
        /// Request Screen Time auth if needed and ensure the current selected mode targets something.
        func ensureAuthorizationAndSelection() async throws {
            if !AuthorizationCenter.shared.authorizationStatus.allowsBlocking {
                try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
                guard AuthorizationCenter.shared.authorizationStatus.allowsBlocking else {
                    throw AppError.unknown(description: "Screen Time permission not granted.")
                }
            }
            if let sm = selectedMode, !sm.selectedApps.hasBlockingTargets {
                throw AppError.invalidModeSelection
            }
        }
    }


struct EmergencyChallenge: Identifiable {
    let id = UUID()
    let start: Date?
    private(set) var solved = 0
    private let operands = Array((2...19).shuffled().prefix(3)).map { ($0, Int.random(in: 2...12)) }
    var complete: Bool { solved == operands.count }

    var question: String {
        guard !complete else { return "" }
        let (a, b) = operands[solved]
        return "\(a) + \(b)"
    }

    static func typedAnswer(_ text: String) -> String? {
        let digits = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...2).contains(digits.count), digits.allSatisfy({ $0.isNumber && $0.wholeNumberValue.map { (0...9).contains($0) } == true }) else { return nil }
        return digits.compactMap { $0.wholeNumberValue }.map(String.init).joined()
    }

    mutating func submit(_ answer: String) -> Bool {
        guard !complete else { return false }
        let (a, b) = operands[solved]
        guard Int(answer) == a + b else { return false }
        solved += 1
        return true
    }
}
