import Foundation
import XCTest
@testable import justnoiseradio

final class EchoNameStoreTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("EchoNameTests-\(UUID().uuidString)", isDirectory: true)
    private let accountID = UUID()
    private var store: EchoNameStore {
        EchoNameStore(accountID: accountID, applicationSupportDirectory: root)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    func testCleaningMakesOneLineAndPreservesWholeGraphemes() {
        XCTAssertNil(EchoNameStore.cleaned("  \t\n\u{0}\u{200B}\u{202E}"))
        XCTAssertEqual(EchoNameStore.cleaned(" \u{0}Jo\t \nLe\u{202E}e  "), "Jo Lee")
        let twenty = String(repeating: "e\u{301}", count: 19) + "👩🏽‍🚀"
        XCTAssertEqual(EchoNameStore.cleaned(twenty + "X"), twenty)
        XCTAssertEqual(EchoNameStore.cleaned(String(repeating: "x", count: 19) + " next"),
                       String(repeating: "x", count: 19))
    }

    func testAbsentAndBlankNamesLeaveNoFile() throws {
        XCTAssertNil(try store.load())
        try store.save(nil)
        try store.save(" \n ")
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        try store.save("  Jo ")
        XCTAssertEqual(try store.load(), "Jo")
        try store.save("\t\u{0}")
        XCTAssertNil(try store.load())
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    func testReplacementIsAccountScopedProtectedAndExcludedFromBackup() throws {
        let other = EchoNameStore(accountID: UUID(), applicationSupportDirectory: root)
        try store.save("Jo")
        XCTAssertNil(try other.load())
        try other.save("Sam")
        try store.save(" Lee ")
        XCTAssertEqual(try store.load(), "Lee")
        let data = try Data(contentsOf: store.fileURL)
        let entry = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(entry.keys), ["schemaVersion", "accountID", "name"])
        XCTAssertEqual(entry["schemaVersion"] as? Int, 1)
        XCTAssertEqual(entry["accountID"] as? String, accountID.uuidString)
        let folder = store.fileURL.deletingLastPathComponent()
        let values = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
        #if !targetEnvironment(simulator)
        let attributes = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)
        XCTAssertEqual(attributes[.protectionKey] as? FileProtectionType, .complete)
        #endif
        try store.save(nil)
        XCTAssertNil(try store.load())
        XCTAssertEqual(try other.load(), "Sam")
    }

    func testCorruptAndMismatchedFilesCanBeRemovedWithoutReadingTheirContents() throws {
        let other = EchoNameStore(accountID: UUID(), applicationSupportDirectory: root)
        try other.save("Sam")
        for bytes in [try Data(contentsOf: other.fileURL), Data("invalid".utf8)] {
            try bytes.write(to: store.fileURL)
            XCTAssertThrowsError(try store.load())
            XCTAssertThrowsError(try store.save("Jo"))
            XCTAssertEqual(try Data(contentsOf: store.fileURL), bytes)
            try store.save(nil)
            XCTAssertNil(try store.load())
        }
        XCTAssertEqual(try other.load(), "Sam")
    }

    func testSymlinkToAnotherAccountIsRejectedForEveryOperation() throws {
        let other = EchoNameStore(accountID: UUID(), applicationSupportDirectory: root)
        try other.save("Sam")
        try FileManager.default.createSymbolicLink(at: store.fileURL, withDestinationURL: other.fileURL)
        XCTAssertThrowsError(try store.load())
        XCTAssertThrowsError(try store.save("Jo"))
        XCTAssertThrowsError(try store.save(nil))
        XCTAssertEqual(try other.load(), "Sam")
    }

    func testAccountDeletionRetriesOnlyTheMarkedOwnerWithEitherMarker() throws {
        let suite = "EchoNameCleanup-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let other = EchoNameStore(accountID: UUID(), applicationSupportDirectory: root)
        try other.save("Sam")
        let documents = root.appendingPathComponent("Documents", isDirectory: true)
        let temporary = root.appendingPathComponent("tmp", isDirectory: true)
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)

        func cleaner(_ files: AccountDeletionFileSystem = .live) -> LocalAccountDataCleaner {
            LocalAccountDataCleaner(
                standardDefaults: defaults, sharedDefaults: defaults, fileSystem: files,
                documentsDirectory: documents, temporaryDirectory: temporary,
                applicationSupportDirectory: root
            )
        }
        // Resolve both aliases at the same time, once the test file exists.
        // On iPhone the missing file may still carry the /private/var prefix.
        let target = store.fileURL
        let files = AccountDeletionFileSystem.live
        let interrupted = cleaner(AccountDeletionFileSystem(
            fileExists: files.fileExists,
            contentsOfDirectory: files.contentsOfDirectory,
            isRegularFile: files.isRegularFile,
            removeItem: { url in
                if url.resolvingSymlinksInPath().path == target.resolvingSymlinksInPath().path {
                    throw CocoaError(.fileWriteNoPermission)
                }
                try files.removeItem(url)
            }
        ))

        for fallback in [false, true] {
            try store.save("Jo")
            if fallback {
                interrupted.markFallbackCleanupPending(accountID: accountID)
            } else {
                try interrupted.markCleanupPending(accountID: accountID)
            }
            XCTAssertThrowsError(try interrupted.purgePersistedAccountData())
            XCTAssertTrue(interrupted.hasPendingCleanup)
            XCTAssertEqual(try store.load(), "Jo")
            let retry = cleaner()
            try retry.purgePersistedAccountData()
            try retry.purgePersistedAccountData()
            try retry.clearCleanupMarker()
            XCTAssertFalse(retry.hasPendingCleanup)
            XCTAssertNil(try store.load())
            XCTAssertEqual(try other.load(), "Sam")
        }

        let legacy = cleaner()
        try legacy.markCleanupPending()
        try legacy.purgePersistedAccountData()
        XCTAssertEqual(try other.load(), "Sam", "A legacy marker cannot imply an owner.")
    }
}
