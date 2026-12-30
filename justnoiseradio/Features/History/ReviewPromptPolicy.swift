import Foundation

/// Decides when Zap may hand over to the system App Store rating request.
///
/// Mirrors `product/behavior/review-prompt-policy.v1.json` and the Android
/// `ReviewPromptPolicy`. There is no custom "do you like Justnoise?" pre-prompt, no gating
/// and no incentive: the app only decides *whether* to ask, and Apple decides whether the
/// system sheet actually appears (at most three times per year per user).
///
/// State is install-level counters, dates and the app version string only. It never
/// contains a Zap identifier, tag payload or session ID.
struct ReviewPromptPolicy {
    static let minimumSessionDuration: TimeInterval = 20 * 60
    static let requiredQualifyingSessions = 3
    static let minimumInstallAge: TimeInterval = 3 * 24 * 60 * 60
    static let minimumIntervalBetweenPrompts: TimeInterval = 90 * 24 * 60 * 60

    struct State: Equatable {
        var firstLaunchDate: Date
        var qualifyingSessionCount: Int
        var lastPromptVersion: String?
        var lastPromptDate: Date?
    }

    /// Only completed sessions count; interrupted sessions and Emergency Unzap never do.
    static func isQualifyingSession(
        duration: TimeInterval,
        interrupted: Bool,
        endedByEmergency: Bool
    ) -> Bool {
        !interrupted && !endedByEmergency && duration >= minimumSessionDuration
    }

    static func isEligible(_ state: State, currentVersion: String, now: Date) -> Bool {
        // A negative age (clock moved back) also fails this check, so first launch never asks.
        guard now.timeIntervalSince(state.firstLaunchDate) >= minimumInstallAge else { return false }
        guard state.qualifyingSessionCount >= requiredQualifyingSessions else { return false }
        if let lastVersion = state.lastPromptVersion, lastVersion == currentVersion { return false }
        if let lastDate = state.lastPromptDate,
           now.timeIntervalSince(lastDate) < minimumIntervalBetweenPrompts {
            return false
        }
        return true
    }
}

/// Local persistence for `ReviewPromptPolicy`.
///
/// These keys are installation state, like emergency credits, and are deliberately not in
/// `LocalAccountDataCleaner.accountOwnedStandardDefaultsKeys`: deleting an account must not
/// reset the once-per-version / 90-day limits.
final class ReviewPromptStore {
    enum Keys {
        static let firstLaunchDate = "jn_review_prompt_first_launch_date_v1"
        static let qualifyingSessionCount = "jn_review_prompt_qualifying_sessions_v1"
        static let lastPromptVersion = "jn_review_prompt_last_version_v1"
        static let lastPromptDate = "jn_review_prompt_last_date_v1"

        static let all: Set<String> = [
            firstLaunchDate, qualifyingSessionCount, lastPromptVersion, lastPromptDate,
        ]
    }

    private let defaults: UserDefaults
    private let installDateHint: () -> Date?

    /// `installDateHint` lets users updating from an older version keep their real install
    /// age (the app's Documents folder is created at install), instead of restarting the
    /// 3-day wait on the first launch of this version.
    init(
        defaults: UserDefaults = .standard,
        installDateHint: @escaping () -> Date? = ReviewPromptStore.documentsDirectoryCreationDate
    ) {
        self.defaults = defaults
        self.installDateHint = installDateHint
    }

    /// Records the first-launch date once. Safe to call on every launch.
    @discardableResult
    func registerLaunch(now: Date = Date()) -> Date {
        if let stored = defaults.object(forKey: Keys.firstLaunchDate) as? Date {
            return stored
        }
        var firstLaunch = now
        if let hint = installDateHint(), hint < now {
            firstLaunch = hint
        }
        defaults.set(firstLaunch, forKey: Keys.firstLaunchDate)
        return firstLaunch
    }

    func state(now: Date = Date()) -> ReviewPromptPolicy.State {
        ReviewPromptPolicy.State(
            firstLaunchDate: registerLaunch(now: now),
            qualifyingSessionCount: max(0, defaults.integer(forKey: Keys.qualifyingSessionCount)),
            lastPromptVersion: defaults.string(forKey: Keys.lastPromptVersion),
            lastPromptDate: defaults.object(forKey: Keys.lastPromptDate) as? Date
        )
    }

    /// Counts a finished session and returns whether the completion screen should ask now.
    /// Non-qualifying sessions are ignored and never ask.
    func recordCompletedSession(
        duration: TimeInterval,
        interrupted: Bool,
        endedByEmergency: Bool,
        appVersion: String,
        now: Date = Date()
    ) -> Bool {
        guard ReviewPromptPolicy.isQualifyingSession(
            duration: duration,
            interrupted: interrupted,
            endedByEmergency: endedByEmergency
        ) else { return false }

        var current = state(now: now)
        current.qualifyingSessionCount += 1
        defaults.set(current.qualifyingSessionCount, forKey: Keys.qualifyingSessionCount)
        return ReviewPromptPolicy.isEligible(current, currentVersion: appVersion, now: now)
    }

    /// Call when the system review request was actually made.
    func recordPrompt(appVersion: String, now: Date = Date()) {
        defaults.set(appVersion, forKey: Keys.lastPromptVersion)
        defaults.set(now, forKey: Keys.lastPromptDate)
    }

    static func currentAppVersion(bundle: Bundle = .main) -> String {
        bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
    }

    static func documentsDirectoryCreationDate() -> Date? {
        guard let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return nil
        }
        return attributes[.creationDate] as? Date
    }
}
