import XCTest
@testable import justnoiseradio

final class StartQueueTests: XCTestCase {
    func testRetryPolicy() {
        XCTAssertEqual(ScheduledStartUpload.retryDelay(status: nil, attempt: 0), 60)
        XCTAssertEqual(ScheduledStartUpload.retryDelay(status: 429, attempt: 1), 300)
        XCTAssertEqual(ScheduledStartUpload.retryDelay(status: 503, attempt: 2), 1800)
        XCTAssertNil(ScheduledStartUpload.retryDelay(status: 401, attempt: 0))
        XCTAssertNil(ScheduledStartUpload.retryDelay(status: 503, attempt: 5))
    }

    func testSeparateRecordsDuplicateSuppressionAndDeletion() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let queue = ScheduledStartQueue(directory: directory, defaults: defaults)
        defer { queue.clear(); defaults.removePersistentDomain(forName: suite) }
        let date = Date(timeIntervalSince1970: 1767268800)
        func add(_ day: Int, repeatable: Bool = true) throws -> URL? {
            try queue.record(schedule: "private-name", planned: 1, recurring: repeatable,
                             now: date.addingTimeInterval(Double(day * 86400)))
        }
        XCTAssertNil(try add(0))
        queue.configure(token: "test", distinctID: "test-user")
        let first = try XCTUnwrap(add(0))
        XCTAssertNil(try add(0))
        let second = try XCTUnwrap(add(1))
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(queue.files.count, 2)
        let bytes = try Data(contentsOf: first)
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("private-name"))
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String:Any])
        let event = try XCTUnwrap((payload["batch"] as? [[String:Any]])?.first)
        XCTAssertEqual(event["uuid"] as? String, first.deletingPathExtension().lastPathComponent)
        XCTAssertEqual(event["timestamp"] as? String, ISO8601DateFormatter().string(from: date))
        XCTAssertNotNil(try add(2, repeatable: false))
        XCTAssertNil(try add(3, repeatable: false))
        defaults.set(true, forKey: SharedKeys.accountDeletionQuiescenceKey)
        XCTAssertNil(try add(4))
        queue.clear()
        XCTAssertTrue(queue.files.isEmpty)
        XCTAssertFalse(queue.enabled)
    }
}

extension StartQueueTests {
    func testAccountChangeAndSignOutInvalidateUploads() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let queue = ScheduledStartQueue(directory: directory, defaults: defaults)
        defer { queue.clear(); defaults.removePersistentDomain(forName: suite) }
        queue.configure(token: "test", distinctID: "alice")
        let file = try XCTUnwrap(queue.record(schedule: "work", planned: 1, recurring: false, now: Date()))
        let data = try Data(contentsOf: file)
        XCTAssertTrue(queue.owns(file))
        queue.configure(token: "test", distinctID: "bob")
        XCTAssertTrue(queue.files.isEmpty)
        XCTAssertNotNil(try queue.record(schedule: "work", planned: 1, recurring: false, now: Date()))
        try data.write(to: file)
        XCTAssertFalse(queue.owns(file))
        queue.clear()
        XCTAssertNil(queue.owner)
        XCTAssertFalse(queue.enabled)
        XCTAssertTrue(queue.files.isEmpty)
    }
}
