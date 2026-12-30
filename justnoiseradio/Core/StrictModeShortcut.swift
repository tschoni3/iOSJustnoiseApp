import AppIntents
import Foundation
import Observation

/// An explicit test is local to the visible setup flow. Never persist an override
/// that could unexpectedly open JustNoise after the guide closes or the app restarts.
@MainActor @Observable
final class StrictModeShortcut {
    static let shared = StrictModeShortcut()
    // Exported on iOS 27 with the Settings-opened trigger. Opening the preview
    // cannot tell us whether the user added the shortcut or enabled the trigger.
    static let templateURL = URL(string: "https://www.icloud.com/shortcuts/f910a9e1e1834bf090a10abd075c7535")!
    static let shortcutsURL = URL(string: "shortcuts://")!
    static let lastReturnKey = "jn_last_settings_return_v1"

    enum TestState: Equatable {
        case idle, waiting, returning, passed, missed, unavailable
    }

    private(set) var state: TestState = .idle
    private var requestedAt: Date?
    private var generation = 0

    func beginTest(now: Date = Date()) {
        generation += 1
        requestedAt = now
        state = .waiting
    }

    func close() {
        generation += 1
        requestedAt = nil
        state = .idle
    }

    func returnedToGuide() {
        guard state == .waiting else { return }
        requestedAt = nil
        state = .missed
    }

    /// The action can also be run manually. A past return is not proof of
    /// the automation's trigger or whether it is still enabled.
    func run(in defaults: UserDefaults, now: Date = Date(), canReturn: Bool,
             open: () async throws -> Void) async throws {
        let age = requestedAt.map { now.timeIntervalSince($0) }
        let testing = state == .waiting && age.map { (0..<20).contains($0) } == true
        requestedAt = nil
        guard defaults.bool(forKey: SharedKeys.strictModeKey),
              !defaults.bool(forKey: SharedKeys.accountDeletionQuiescenceKey),
              testing || StrictMode.sessionRunning(in: defaults) else { return }
        guard canReturn else {
            if testing { state = .unavailable }
            return
        }

        let attempt = generation
        if testing { state = .returning }
        do {
            try await open()
            defaults.set(now.timeIntervalSince1970, forKey: Self.lastReturnKey)
            if testing && generation == attempt { state = .passed }
        } catch {
            if testing && generation == attempt { state = .unavailable }
            throw error
        }
    }
}

struct ProtectSettingsIntent: AppIntent, ForegroundContinuableIntent {
    static var title: LocalizedStringResource = "Protect iOS Settings"
    static var description = IntentDescription("Return to JustNoise during a Strict Mode session or a setup test.")

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }

    @MainActor
    func perform() async throws -> some IntentResult {
        let canReturn: Bool
        if #available(iOS 26.0, *) {
            let mode = systemContext.currentMode
            canReturn = mode == .background && mode.canContinueInForeground
        } else {
            canReturn = true
        }
        try await StrictModeShortcut.shared.run(in: JNShared.suite, canReturn: canReturn) {
            if #available(iOS 26.0, *) {
                try await continueInForeground(alwaysConfirm: false)
            } else {
                try await requestToContinueInForeground()
            }
        }
        return .result()
    }
}

// Older automations use a Boolean action and their own Open App step.
struct StrictModeStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "Is Strict Mode Active"
    static var description = IntentDescription("Returns true only during a JustNoise session with Strict Mode enabled.")

    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        .result(value: StrictMode.locked(in: JNShared.suite))
    }
}
