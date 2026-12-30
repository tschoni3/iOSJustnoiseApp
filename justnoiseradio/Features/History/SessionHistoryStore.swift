import Foundation

struct SessionHistoryStore {
    private let defaults: UserDefaults
    private let owner: UUID

    // Build 49 could copy the entire unowned device history into one account
    // and append new rows without provenance. Neither old key is safe to read.
    // Leave both untouched on upgrade, including corrupt or unknown fields.
    private var key: String { "sessionHistory.v2." + owner.uuidString }

    init(defaults: UserDefaults = .standard, owner: UUID) {
        self.defaults = defaults
        self.owner = owner
    }

    func removeAll() {
        defaults.removeObject(forKey: key)
        defaults.removeObject(forKey: "sessionHistory." + owner.uuidString)
    }

    func load() throws -> [Session] {
        try JSONDecoder().decode([Session].self, from: storedData())
    }

    func append(_ session: Session) throws {
        // Old rows may contain additional fields. Validate the existing UTF-8 array
        // and append in place so those rows survive without entering the Session model.
        var data = try storedData()
        let isEmpty = try JSONDecoder().decode([Session].self, from: data).isEmpty
        guard !data.contains(0), let end = data.lastIndex(of: UInt8(ascii: "]")) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        data.removeSubrange(end...)
        if !isEmpty { data.append(UInt8(ascii: ",")) }
        data.append(try JSONEncoder().encode(session))
        data.append(UInt8(ascii: "]"))
        defaults.set(data, forKey: key)
    }

    private func storedData() throws -> Data {
        guard let existing = defaults.object(forKey: key) else { return Data("[]".utf8) }
        guard let data = existing as? Data else { throw CocoaError(.fileReadCorruptFile) }
        return data
    }
}
