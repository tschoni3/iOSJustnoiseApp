import Foundation

/// Only an explicit choice on this iPhone survives a Zap. Keep this available
/// to account deletion even if the Echo interface is compiled out.
struct EchoReplyStore {
    enum Choice: String, Codable { case onDevice, externalAI }

    private struct Entry: Codable {
        let version: Int
        let owner: UUID
        let choice: Choice
    }

    let accountID: UUID
    let fileURL: URL
    private let folder: URL

    init(accountID: UUID, applicationSupportDirectory: URL? = nil) {
        let base = applicationSupportDirectory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.accountID = accountID
        folder = base.appendingPathComponent("EchoReplies", isDirectory: true)
        fileURL = folder.appendingPathComponent(accountID.uuidString + ".json", isDirectory: false)
    }

    func load() throws -> Choice? {
        guard try hasFile() else { return nil }
        let entry = try JSONDecoder().decode(Entry.self, from: Data(contentsOf: fileURL))
        guard entry.version == 1, entry.owner == accountID else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return entry.choice
    }

    func save(_ choice: Choice) throws {
        _ = try hasFile() // Never follow a redirected directory or file.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var directory = folder
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try directory.setResourceValues(flags)
        let entry = Entry(version: 1, owner: accountID, choice: choice)
        try JSONEncoder().encode(entry).write(to: fileURL, options: [.atomic, .completeFileProtection])
    }

    func removeAll(removeItem: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }) throws {
        if try hasFile() { try removeItem(fileURL) }
    }

    private func hasFile() throws -> Bool {
        do {
            guard try FileManager.default.attributesOfItem(atPath: folder.path)[.type] as? FileAttributeType == .typeDirectory,
                  try FileManager.default.attributesOfItem(atPath: fileURL.path)[.type] as? FileAttributeType == .typeRegular else {
                throw CocoaError(.fileReadInvalidFileName)
            }
            return true
        } catch CocoaError.fileReadNoSuchFile {
            return false
        } catch CocoaError.fileNoSuchFile {
            return false
        }
    }
}
