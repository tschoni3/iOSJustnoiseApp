import Foundation
import OSLog

/// Each accepted occurrence owns a separate file. Never use the UI's single
/// "last fired" marker as an event queue. A retry sends the identical UUID/date.
struct ScheduledStartQueue {
    let directory: URL
    let defaults: UserDefaults
    static let configKey = "jn_schedule_analytics_config"
    static let occurrenceKey = "jn_schedule_analytics_occurrence"
    static var shared: Self? {
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: SharedKeys.appGroupID) else { return nil }
        return Self(directory: root.appendingPathComponent("ScheduleUploads", isDirectory: true), defaults: JNShared.suite)
    }

    var owner: String? { defaults.dictionary(forKey: Self.configKey)?["id"] as? String }

    func owns(_ file: URL) -> Bool {
        guard enabled, let owner, let data = try? Data(contentsOf: file),
              let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let batch = body["batch"] as? [[String: Any]], batch.count == 1 else { return false }
        return batch.first?["distinct_id"] as? String == owner
    }

    var enabled: Bool {
        !defaults.bool(forKey: SharedKeys.accountDeletionQuiescenceKey)
            && defaults.dictionary(forKey: Self.configKey) != nil
    }

    func configure(token: String, distinctID: String) {
        guard !defaults.bool(forKey: SharedKeys.accountDeletionQuiescenceKey),
              !token.isEmpty, !distinctID.isEmpty else { return }
        if owner != distinctID { clear() }
        defaults.set(["token": token, "id": distinctID], forKey: Self.configKey)
        defaults.synchronize()
    }

    func clear() {
        defaults.removeObject(forKey: Self.configKey)
        defaults.removeObject(forKey: Self.occurrenceKey)
        defaults.synchronize()
        try? FileManager.default.removeItem(at: directory)
    }

    func record(schedule: String, planned: Int, recurring: Bool, now: Date, calendar: Calendar = .current) throws -> URL? {
        guard enabled, let config = defaults.dictionary(forKey: Self.configKey) as? [String:String],
              let token = config["token"], let id = config["id"] else { return nil }
        // iOS can deliver the same interval callback again. A repeating arm
        // keeps its original planned epoch across multiple local dates.
        let day = recurring ? Int(calendar.startOfDay(for: now).timeIntervalSince1970) : 0
        let key = "\(schedule):\(planned):\(day)"
        guard defaults.string(forKey: Self.occurrenceKey) != key else { return nil }
        let uuid = UUID().uuidString
        let body: [String:Any] = ["api_key": token, "batch": [[
            "event": "scheduled_session_start_observed", "distinct_id": id,
            "uuid": uuid, "timestamp": ISO8601DateFormatter().string(from: now),
            "properties": ["recurring": recurring, "source": "ios_monitor"] as [String:Any]
        ]]]
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent(uuid + ".json")
        try JSONSerialization.data(withJSONObject: body).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        guard enabled, owner == id else { try? fm.removeItem(at: file); return nil }
        defaults.set(key, forKey: Self.occurrenceKey)
        defaults.synchronize()
        return file
    }

    var files: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
    }
}

/// One background session owned by the monitor. iOS delivers outstanding
/// completions to the containing app when the extension has exited.
final class ScheduledStartUpload: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let identifier = "stilltschoni.justnoiseradio.monitor.starts.v1"
    static let shared = ScheduledStartUpload()
    private let lock = NSLock()
    private var connection: URLSession?
    private var completion: (() -> Void)?
    private let log = Logger(subsystem: "stilltschoni.justnoiseradio", category: "schedule.upload")

    private func session() -> URLSession {
        if let connection { return connection }
        let config = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        config.sharedContainerIdentifier = SharedKeys.appGroupID
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        config.timeoutIntervalForResource = 7 * 86400
        let value = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        connection = value
        return value
    }

    func start(schedule: String, planned: Int, recurring: Bool, now: Date) {
        lock.lock()
        defer { lock.unlock() }
        guard let queue = ScheduledStartQueue.shared, queue.enabled else { return }
        do {
            let file = try queue.record(schedule: schedule, planned: planned, recurring: recurring, now: now)
            let client = session()
            if let file { submit(file, via: client) }
            retryPending(queue, via: client, excluding: file)
        } catch { log.error("Failed to persist scheduled start") }
    }

    static func retryDelay(status: Int?, attempt: Int) -> TimeInterval? {
        let backoff: [TimeInterval] = [60, 300, 1800, 7200, 21600]
        guard backoff.indices.contains(attempt) else { return nil }
        if let status, ![408, 429].contains(status), !(500...599).contains(status) { return nil }
        return backoff[attempt]
    }

    private func submit(_ file: URL, via client: URLSession, attempt: Int = 0, delay: TimeInterval? = nil) {
        guard ScheduledStartQueue.shared?.owns(file) == true else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        var request = URLRequest(url: URL(string: "https://us.i.posthog.com/batch")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let task = client.uploadTask(with: request, fromFile: file)
        task.taskDescription = file.lastPathComponent + "|" + String(attempt)
        if let delay { task.earliestBeginDate = Date().addingTimeInterval(delay) }
        task.resume()
    }

    private func retryPending(_ queue: ScheduledStartQueue, via client: URLSession, excluding: URL?) {
        let pending = queue.files.filter { $0 != excluding }
        guard !pending.isEmpty else { return }
        client.getAllTasks { tasks in
            let active = Set(tasks.compactMap { $0.taskDescription?.components(separatedBy: "|").first })
            for file in pending where !active.contains(file.lastPathComponent) && FileManager.default.fileExists(atPath: file.path) {
                self.submit(file, via: client)
            }
        }
    }

    func reconnect(_ done: @escaping () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        completion = done
        _ = session()
    }

    func purge() {
        lock.lock()
        defer { lock.unlock() }
        guard let queue = ScheduledStartQueue.shared else { return }
        let pending = !queue.files.isEmpty
        queue.clear()
        if pending || connection != nil {
            session().invalidateAndCancel()
            connection = nil
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let parts = task.taskDescription?.components(separatedBy: "|") ?? []
        guard let queue = ScheduledStartQueue.shared, let name = parts.first,
              UUID(uuidString: String(name.dropLast(5))) != nil, name.hasSuffix(".json") else { return }
        let file = queue.directory.appendingPathComponent(name)
        if error == nil, let status = (task.response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) {
            try? FileManager.default.removeItem(at: file)
        } else {
            let status = (task.response as? HTTPURLResponse)?.statusCode
            let attempt = Int(parts.last ?? "0") ?? 0
            guard queue.enabled, FileManager.default.fileExists(atPath: file.path),
                  (error as? URLError)?.code != .cancelled,
                  let delay = Self.retryDelay(status: error == nil ? status : nil, attempt: attempt) else {
                // Terminal responses and exhausted retries must not restart at
                // attempt zero when another schedule fires.
                try? FileManager.default.removeItem(at: file)
                log.warning("Scheduled start transfer ended without delivery")
                return
            }
            submit(file, via: session, attempt: attempt + 1, delay: delay)
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        lock.lock()
        let done = completion
        completion = nil
        if done != nil {
            connection = nil
            session.finishTasksAndInvalidate()
        }
        lock.unlock()
        if let done { DispatchQueue.main.async { done() } }
    }
}
