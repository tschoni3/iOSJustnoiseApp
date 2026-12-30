import Foundation

/// Kept separate from saved cards. Removing a Gem must not put it back in the deck.
struct EchoDrawStore {
    let owner: UUID
    let folder: URL
    var file: URL { folder.appendingPathComponent(owner.uuidString + ".json") }

    init(owner: UUID, support: URL) {
        self.owner = owner
        folder = support.appendingPathComponent("EchoDraws", isDirectory: true)
    }

    private func exists() throws -> Bool {
        do {
            let fs = FileManager.default
            guard try fs.attributesOfItem(atPath: folder.path)[.type] as? FileAttributeType == .typeDirectory,
                  try fs.attributesOfItem(atPath: file.path)[.type] as? FileAttributeType == .typeRegular else {
                throw CocoaError(.fileReadInvalidFileName)
            }
            return true
        } catch CocoaError.fileReadNoSuchFile { return false }
        catch CocoaError.fileNoSuchFile { return false }
    }

    func removeAll(removeItem: (URL) throws -> Void) throws {
        if try exists() { try removeItem(file) }
    }

    #if ECHO_ENABLED
    func load() throws -> EchoDraws? {
        guard try exists() else { return nil }
        let draws = try JSONDecoder().decode(EchoDraws.self, from: Data(contentsOf: file))
        guard draws.owner == owner, draws.valid else { throw CocoaError(.fileReadCorruptFile) }
        return draws
    }

    func save(_ draws: EchoDraws) throws {
        _ = try exists()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var url = folder, flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try url.setResourceValues(flags)
        try JSONEncoder().encode(draws).write(to: file, options: [.atomic, .completeFileProtection])
    }
    #endif
}

#if ECHO_ENABLED
import CryptoKit
import Observation

/// One current Zap marker, no visit log. Only a reveal consumes an event.
struct EchoDraws: Codable {
    static let titles = EchoEvent.all.map(\.title)
    let owner: UUID
    private var marker: Data = Data()
    private(set) var remaining = titles.shuffled()
    private(set) var last: String?
    private(set) var count = 0
    private(set) var openID: UUID?

    init(identity: EchoIdentity) {
        owner = identity.accountID
        start(identity)
    }

    mutating func start(_ identity: EchoIdentity) {
        let key = identity.accountID.uuidString + String(identity.start.timeIntervalSinceReferenceDate.bitPattern)
        let current = Data(SHA256.hash(data: Data(key.utf8)))
        guard current != marker else { return }
        marker = current
        count = 0
        openID = nil
    }

    var valid: Bool {
        let unique = Set(remaining)
        return unique.count == remaining.count && unique.isSubset(of: Self.titles)
            && !remaining.isEmpty && (0...2).contains(count)
            && (openID == nil || (count > 0 && last != nil))
            && (last.map { Self.titles.contains($0) && remaining.first != $0
                && (remaining.count == Self.titles.count || !unique.contains($0)) } ?? true)
    }
    var finished: Bool { count == 2 && openID == nil }
    var event: EchoEvent? { openID == nil ? nil : last.flatMap(EchoEvent.named) }

    mutating func shuffle() {
        guard openID == nil, !finished else { return }
        let previous = remaining.first
        remaining.shuffle()
        if let index = remaining.firstIndex(where: { $0 != previous && $0 != last }) {
            remaining.swapAt(0, index)
        }
    }

    mutating func draw() {
        guard openID == nil, !finished, !remaining.isEmpty else { return }
        last = remaining.removeFirst()
        count += 1
        openID = UUID()
        if remaining.isEmpty {
            remaining = Self.titles.shuffled()
            if remaining.first == last { remaining.swapAt(0, Int.random(in: 1..<remaining.count)) }
        }
    }

    mutating func retire() { openID = nil }
}

@MainActor @Observable
final class EchoEventRound {
    enum Editor { case words, sketch }
    private let store: EchoDrawStore
    private let identity: EchoIdentity
    private(set) var progress: EchoDraws
    private(set) var storageError = false
    var event: EchoEvent? { progress.event }
    var editor: Editor?
    var flipped = false
    var mark: String?
    var pick = ""
    var ending = ""
    var local = false
    var sketch: EchoSketch?
    var ink = EchoSketch()
    var error: String?
    var parked = false
    var edited: Bool { !pick.isEmpty || mark != nil || sketch != nil }

    init(identity: EchoIdentity, support: URL, saved: [EchoGem]) {
        self.identity = identity
        store = EchoDrawStore(owner: identity.accountID, support: support)
        progress = EchoDraws(identity: identity)
        restore(saved)
    }

    func restore(_ saved: [EchoGem]) {
        do {
            var next = try store.load() ?? EchoDraws(identity: identity)
            next.start(identity)
            // Recover if the app closed between the Gem write and retiring the face.
            if let id = next.openID, saved.contains(where: { $0.id == id }) {
                next.retire()
                try store.save(next)
            }
            if next.openID != progress.openID { clearReaction() }
            progress = next
            storageError = false
        } catch { storageError = true }
    }

    func shuffle() { progress.shuffle() }

    @discardableResult
    private func commit(_ update: (inout EchoDraws) -> Void) -> Bool {
        var next = progress
        update(&next)
        do {
            try store.save(next)
            progress = next
            storageError = false
            return true
        } catch {
            storageError = true
            return false
        }
    }

    func draw() {
        guard !storageError, event == nil, !progress.finished else { return }
        commit { $0.draw() }
    }

    func retire(saved: Bool) -> Bool {
        guard !storageError, event != nil, saved || progress.count == 1, commit({ $0.retire() }) else { return false }
        clearReaction()
        return true
    }

    private func clearReaction() {
        pick = ""; ending = ""; flipped = false; mark = nil; local = false
        editor = nil; sketch = nil; ink = EchoSketch(); error = nil; parked = false
    }

    var snapshot: EchoCard? {
        guard let event else { return nil }
        return EchoCard(index: event.art.rawValue, language: "en", title: event.title,
                        insight: event.front, question: event.back, sketch: sketch,
                        reaction: EchoReaction(words: pick, ending: ending, mark: mark, flipped: flipped))
    }
}
#endif
