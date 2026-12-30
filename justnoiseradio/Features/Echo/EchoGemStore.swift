import Foundation

/// Only an explicitly kept card is durable. A Gem has no link to the originating Zap.
struct EchoGem: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let card: EchoCard
    let savedAt: Date
}

extension Notification.Name {
    /// Settings removed this account's collection. The object is the account UUID only.
    static let echoGemsCleared = Notification.Name("justnoise.echo.gemsCleared")
}

/// This storage boundary also ships when Echo is disabled so deletion stays available.
struct EchoGemStore {
    private struct Collection: Codable {
        let schemaVersion: Int
        let accountID: UUID
        let gems: [EchoGem]
    }

    private let accountID: UUID
    private let directory: URL
    let fileURL: URL

    init(
        accountID: UUID,
        applicationSupportDirectory: URL = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        )[0]
    ) {
        self.accountID = accountID
        directory = applicationSupportDirectory.appendingPathComponent("EchoGems", isDirectory: true)
        fileURL = directory.appendingPathComponent(accountID.uuidString + ".json", isDirectory: false)
    }

    /// Check metadata only. An unreadable collection can still be explicitly removed.
    func hasSavedGems() throws -> Bool {
        try exists(directory, as: .typeDirectory) && exists(fileURL, as: .typeRegular)
    }

    func load() throws -> [EchoGem] {
        guard try hasSavedGems() else { return [] }
        let collection = try JSONDecoder().decode(Collection.self, from: Data(contentsOf: fileURL))
        guard collection.accountID == accountID,
              (1...3).contains(collection.schemaVersion),
              collection.schemaVersion >= 2 || collection.gems.allSatisfy({ $0.card.sketch == nil }),
              collection.schemaVersion >= 3 || collection.gems.allSatisfy({ $0.card.reaction == nil }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try validate(collection.gems)
        return collection.gems
    }

    func save(_ gems: [EchoGem]) throws {
        try validate(gems)
        // A failed read or an unsupported version must not be overwritten on retry.
        _ = try load()
        guard !gems.isEmpty else { return try removeAll() }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Exclude the directory before any data is written, including atomic replacements.
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        // Older readers must refuse illustrated files rather than dropping unknown strokes on save.
        let version = gems.contains { $0.card.reaction != nil } ? 3 : (gems.contains { $0.card.sketch != nil } ? 2 : 1)
        let collection = Collection(schemaVersion: version, accountID: accountID, gems: gems)
        try JSONEncoder().encode(collection).write(to: fileURL, options: [.atomic, .completeFileProtection])
    }

    func removeAll(
        removeItem: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }
    ) throws {
        if try hasSavedGems() { try removeItem(fileURL) }
    }

    private func validate(_ gems: [EchoGem]) throws {
        guard Set(gems.map(\.id)).count == gems.count,
              gems.allSatisfy({ (0..<6).contains($0.card.index) && $0.card.sketch?.isValidForStorage != false }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
    }

    /// Reject links and directories in place of another account's file. Distinguish a
    /// missing file from protected data being inaccessible while the phone is locked.
    private func exists(_ url: URL, as expected: FileAttributeType) throws -> Bool {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard attributes[.type] as? FileAttributeType == expected else {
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
