import Foundation

struct Session: Identifiable, Hashable, Codable {
    let id: UUID
    let startDate: Date
    let duration: TimeInterval
    let modeName: String?

    init(
        id: UUID = UUID(),
        startDate: Date,
        duration: TimeInterval,
        modeName: String? = nil
    ) {
        self.id = id
        self.startDate = startDate
        self.duration = duration
        self.modeName = modeName
    }
}
