import Foundation

/// This account's optional greeting stays on the device. Deletion also works in
/// builds where Echo's conversation UI is disabled.
struct EchoNameStore {
    private struct Entry: Codable {
        let schemaVersion: Int
        let accountID: UUID
        let name: String
    }

    private let accountID: UUID
    private let directory: URL
    let fileURL: URL

    init(accountID: UUID, applicationSupportDirectory: URL? = nil) {
        let root = applicationSupportDirectory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.accountID = accountID
        directory = root.appendingPathComponent("EchoNames", isDirectory: true)
        fileURL = directory.appendingPathComponent(accountID.uuidString + ".json", isDirectory: false)
    }

    static func cleaned(_ raw: String) -> String? {
        // Keep joiners inside graphemes such as family emoji and compound letters.
        var line = ""
        for scalar in raw.unicodeScalars {
            if scalar.properties.isWhitespace {
                line.append(" ")
            } else if !CharacterSet.controlCharacters.contains(scalar) || scalar == "\u{200C}" || scalar == "\u{200D}" {
                line.unicodeScalars.append(scalar)
            }
        }
        let edges = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        let words = line.trimmingCharacters(in: edges).split(separator: " ").joined(separator: " ")
        let name = String(words.prefix(20)).trimmingCharacters(in: edges)
        return name.isEmpty ? nil : name
    }

    func load() throws -> String? {
        guard try hasFile() else { return nil }
        let entry = try JSONDecoder().decode(Entry.self, from: Data(contentsOf: fileURL))
        guard entry.schemaVersion == 1, entry.accountID == accountID, Self.cleaned(entry.name) == entry.name else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return entry.name
    }

    func save(_ name: String?) throws {
        guard let name = name.flatMap(Self.cleaned) else { return try removeAll() }
        // Do not overwrite another owner's file, an unknown version or unreadable data.
        _ = try load()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        let entry = Entry(schemaVersion: 1, accountID: accountID, name: name)
        try JSONEncoder().encode(entry).write(to: fileURL, options: [.atomic, .completeFileProtection])
    }

    func removeAll(
        removeItem: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }
    ) throws {
        if try hasFile() { try removeItem(fileURL) }
    }

    /// Metadata is enough to erase a corrupt file. Reject links and propagate
    /// permission errors so an incomplete account deletion is retried.
    private func hasFile() throws -> Bool {
        do {
            let folder = try FileManager.default.attributesOfItem(atPath: directory.path)
            guard folder[.type] as? FileAttributeType == .typeDirectory else {
                throw CocoaError(.fileReadInvalidFileName)
            }
            let file = try FileManager.default.attributesOfItem(atPath: fileURL.path)
            guard file[.type] as? FileAttributeType == .typeRegular else {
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
