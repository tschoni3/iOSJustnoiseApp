import Foundation

struct Session: Identifiable, Hashable, Codable {
    let id: UUID
    let startDate: Date
    let duration: TimeInterval
    let modeName: String?
    // Older rows retain their display name but cannot establish a recurring routine.
    let modeID: UUID?
    let eligibleForRoutine: Bool?

    init(
        id: UUID = UUID(),
        startDate: Date,
        duration: TimeInterval,
        modeName: String? = nil,
        modeID: UUID? = nil,
        eligibleForRoutine: Bool? = nil
    ) {
        self.id = id
        self.startDate = startDate
        self.duration = duration
        self.modeName = modeName
        self.modeID = modeID
        self.eligibleForRoutine = eligibleForRoutine
    }
}
