import XCTest
@testable import justnoiseradio

final class EchoReplyStoreTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("echo-replies-\(UUID())")

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    func testReplyPreferenceIsProtectedIsolatedAndContainsNoConversation() throws {
        let owner = UUID()
        let store = EchoReplyStore(accountID: owner, applicationSupportDirectory: root)
        let other = EchoReplyStore(accountID: UUID(), applicationSupportDirectory: root)
        XCTAssertNil(try store.load())
        try store.save(.externalAI)
        XCTAssertEqual(try EchoReplyStore(accountID: owner, applicationSupportDirectory: root).load(), .externalAI)
        XCTAssertNil(try other.load())
        try other.save(.onDevice)
        let folder = store.fileURL.deletingLastPathComponent()
        XCTAssertTrue(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: store.fileURL)) as? [String: Any])
        XCTAssertEqual(Set(payload.keys), ["version", "owner", "choice"])
        try store.removeAll()
        XCTAssertNil(try store.load())
        XCTAssertEqual(try other.load(), .onDevice)
    }

    func testInvalidFilesNeverAuthorizeSharingOrRedirectWrites() throws {
        let store = EchoReplyStore(accountID: UUID(), applicationSupportDirectory: root)
        let alternate = EchoReplyStore(accountID: UUID(), applicationSupportDirectory: root)
        try alternate.save(.externalAI)
        try FileManager.default.copyItem(at: alternate.fileURL, to: store.fileURL)
        XCTAssertThrowsError(try store.load())
        try Data("invalid".utf8).write(to: store.fileURL)
        XCTAssertThrowsError(try store.load())
        try store.removeAll()
        try FileManager.default.createSymbolicLink(at: store.fileURL, withDestinationURL: alternate.fileURL)
        XCTAssertThrowsError(try store.load())
        XCTAssertThrowsError(try store.save(.onDevice))
        XCTAssertThrowsError(try store.removeAll())
        XCTAssertEqual(try alternate.load(), .externalAI)
    }
}
