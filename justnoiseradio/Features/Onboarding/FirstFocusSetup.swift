import FamilyControls
import Foundation

/// The picker works on a copy. Nothing is persisted until Save mode.
struct FirstFocusSetup {
    private(set) var draft: Mode
    private(set) var isNew: Bool
    private(set) var needsChoice: Bool
    let isReview: Bool

    // A fixed identifier lets repeat tests reuse their own mode without touching
    // an existing Focus or any schedules attached to it.
    private static let reviewID = UUID(uuidString: "A66B0FFD-4876-40CB-A2AC-E10A04FB4E63")!

    static func isReviewMode(_ mode: Mode?) -> Bool {
        mode?.id == reviewID
    }

    private static func availableFocusName(in modes: [Mode]) -> String {
        let taken = Set(modes.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        let base = JNOnboarding.initialMode
        var name = base
        var suffix = 2
        while taken.contains(name.lowercased()) {
            name = "\(base) \(suffix)"
            suffix += 1
        }
        return name
    }

    // Older replays generated "Focus (test)" or "Focus (test 2)" and up.
    // A user-created mode with the same spelling has a different ID.
    static func legacyReviewRename(in modes: [Mode]) -> (index: Int, name: String)? {
        guard let index = modes.firstIndex(where: { isReviewMode($0) }),
              modes[index].name.wholeMatch(of: #/Focus \(test(?: (?:[2-9]|[1-9][0-9]+))?\)/#) != nil
        else { return nil }
        return (index, availableFocusName(in: modes))
    }

    init?(modes: [Mode], selected: Mode?, review: Bool = false) {
        if review {
            let previous = modes.first { $0.id == Self.reviewID }
            draft = Mode(id: Self.reviewID, name: previous?.name ?? Self.availableFocusName(in: modes))
            isNew = previous == nil
            isReview = true
            needsChoice = true
            return
        }
        // An interrupted earlier build may already have a custom first mode.
        if let selected, !Self.isReviewMode(selected), selected.name != JNOnboarding.initialMode { return nil }
        // A replay can now be named Focus too. Never resume it as the real first mode.
        let existing = selected.flatMap { Self.isReviewMode($0) ? nil : $0 }
            ?? modes.first { !Self.isReviewMode($0) && $0.name == JNOnboarding.initialMode }
        draft = existing ?? Mode(name: Self.availableFocusName(in: modes))
        isNew = existing == nil
        isReview = review
        needsChoice = isNew || !draft.selectedApps.hasBlockingTargets
    }

    func targetCount(selected: Mode?) -> Int {
        guard !needsChoice, let selected, selected.id == draft.id else { return 0 }
        let apps = selected.selectedApps
        return apps.applicationTokens.count + apps.categoryTokens.count + apps.webDomainTokens.count
    }

    mutating func accept(_ mode: Mode, in modes: [Mode]) -> Bool {
        guard mode.id == draft.id, mode.name == draft.name, mode.selectedApps.hasBlockingTargets else { return false }
        if isNew {
            guard !modes.contains(where: { $0.id == mode.id || $0.name == mode.name }) else { return false }
        } else {
            guard let current = modes.first(where: { $0.id == mode.id }),
                  current.name == draft.name, (isReview && needsChoice || current.selectedApps == draft.selectedApps) else { return false }
        }
        draft = mode
        isNew = false
        needsChoice = false
        return true
    }
}
