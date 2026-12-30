#if ECHO_ENABLED
import Foundation
import Supabase

@MainActor
protocol EchoProviding {
    func send(_ request: EchoRequest, accountID: UUID) async throws -> EchoResult
}

@MainActor
final class EchoClient: EchoProviding {
    typealias Transport = @MainActor (URLRequest) async throws -> (Data, URLResponse)
    private let owner: @MainActor () -> UUID?
    private let accessToken: @MainActor (UUID) async -> String?
    private let transport: Transport
    private let timeout: Duration

    convenience init() {
        self.init(
            owner: { SupabaseManager.shared.client.auth.currentSession?.user.id },
            accessToken: { await SupabaseManager.shared.currentAccessToken(for: $0) },
            transport: { try await EchoHTTP.send($0) }
        )
    }

    init(
        owner: @escaping @MainActor () -> UUID?,
        accessToken: @escaping @MainActor (UUID) async -> String?,
        transport: @escaping Transport,
        timeout: Duration = .milliseconds(10_200)
    ) {
        self.owner = owner
        self.accessToken = accessToken
        self.transport = transport
        self.timeout = timeout
    }

    func send(_ request: EchoRequest, accountID: UUID) async throws -> EchoResult {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        try Task.checkCancellation()
        let body = try request.validatedBody()
        guard owner() == accountID else { throw EchoFailure.unauthorized }
        let token = try await before(deadline) { [accessToken] in await accessToken(accountID) }
        try Task.checkCancellation()
        guard owner() == accountID, let token, !token.isEmpty,
              token.utf8.allSatisfy({ (33...126).contains($0) }) else { throw EchoFailure.unauthorized }

        var post = URLRequest(url: EchoHTTP.endpoint)
        post.httpMethod = "POST"
        post.httpShouldHandleCookies = false
        post.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        post.setValue("application/json", forHTTPHeaderField: "Content-Type")
        post.setValue("application/json", forHTTPHeaderField: "Accept")
        post.setValue("ios-v2", forHTTPHeaderField: "X-Justnoise-Echo-Style")
        // The optional iOS journal register rules out wordplay and talking
        // objects. Use the existing default v1 voice for the fiction turn.
        if request.isEventPlay {
            post.setValue(nil, forHTTPHeaderField: "X-Justnoise-Echo-Style")
        }
        post.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        post.httpBody = body
        do {
            let (data, response) = try await before(deadline) { [owner, transport, post] in
                guard owner() == accountID else { throw EchoFailure.unauthorized }
                try Task.checkCancellation()
                return try await transport(post)
            }
            try Task.checkCancellation()
            guard owner() == accountID else { throw EchoFailure.unauthorized }
            guard let http = response as? HTTPURLResponse, http.url == EchoHTTP.endpoint else {
                throw EchoFailure.invalid
            }
            guard http.mimeType?.lowercased() == "application/json",
                  (http.textEncodingName?.lowercased() ?? "utf-8") == "utf-8" else {
                throw http.statusCode == 422 ? EchoFailure.refused : EchoFailure.invalid
            }
            return try EchoWire.decode(data, status: http.statusCode, for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let failure as EchoFailure {
            throw failure
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw EchoFailure.timeout
            default: throw EchoFailure.unavailable
            }
        } catch {
            // Never propagate an underlying error with request, server or session details.
            throw EchoFailure.unavailable
        }
    }

    /// One clock budget includes token refresh. A shared auth refresh may outlive cancellation.
    /// Race its value separately so a late token cannot start a POST or retain the draft.
    private func before<T: Sendable>(
        _ deadline: ContinuousClock.Instant, perform: @escaping @MainActor () async throws -> T
    ) async throws -> T {
        try Task.checkCancellation()
        let (values, continuation) = AsyncStream<Result<T, Error>>.makeStream(bufferingPolicy: .bufferingOldest(1))
        let work = Task {
            do {
                try Task.checkCancellation()
                guard ContinuousClock.now < deadline else { throw EchoFailure.timeout }
                let result = try await perform()
                continuation.yield(.success(result))
            } catch {
                continuation.yield(.failure(error))
            }
        }
        let timer = Task {
            try? await Task.sleep(until: deadline, clock: .continuous)
            guard !Task.isCancelled else { return }
            work.cancel()
            continuation.yield(.failure(EchoFailure.timeout))
        }
        defer {
            timer.cancel()
            work.cancel()
            continuation.finish()
        }
        var iterator = values.makeAsyncIterator()
        let result = await withTaskCancellationHandler {
            await iterator.next()
        } onCancel: {
            work.cancel()
            continuation.finish()
        }
        try Task.checkCancellation()
        guard let result, ContinuousClock.now < deadline else { throw EchoFailure.timeout }
        return try result.get()
    }
}

/// One fixed first-party destination. No redirect, credentials store, cookies, disk cache,
/// diagnostic callback or application retry, including for expired sessions.
enum EchoHTTP {
    static let endpoint = URL(string: "https://swift-5e8ce9b2e6d0.herokuapp.com/echo")!

    static func configuration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 10.2
        config.timeoutIntervalForResource = 10.2
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        return config
    }

    private static let session = URLSession(configuration: configuration())

    static func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try Task.checkCancellation()
        guard request.url == endpoint, request.httpMethod == "POST" else { throw EchoFailure.invalid }
        let (bytes, response) = try await session.bytes(for: request, delegate: NoRedirect())
        return try await withTaskCancellationHandler {
            var data = Data()
            for try await byte in bytes {
                guard data.count < EchoWire.responseLimit else {
                    bytes.task.cancel()
                    throw (response as? HTTPURLResponse)?.statusCode == 422 ? EchoFailure.refused : EchoFailure.invalid
                }
                data.append(byte)
            }
            return (data, response)
        } onCancel: {
            bytes.task.cancel()
        }
    }

    final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }
}
#endif
