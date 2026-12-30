import Foundation
import os
import Supabase

/// The email callback can relaunch the app. Preserve only its PKCE verifier in
/// the Keychain. A recovery session must never become the app's signed-in user.
final class RecoveryStorage: AuthLocalStorage {
    static let sessionKey = "justnoise.password-recovery.v1"
    static let verifierKey = sessionKey + "-code-verifier"
    private let keychain: any AuthLocalStorage
    private let session = OSAllocatedUnfairLock<Data?>(initialState: nil)

    init(keychain: any AuthLocalStorage = AuthClient.Configuration.defaultLocalStorage) {
        self.keychain = keychain
    }

    func retrieve(key: String) throws -> Data? {
        switch key {
        case Self.sessionKey: return session.withLock { $0 }
        case Self.verifierKey: return try? keychain.retrieve(key: key)
        default: return nil // Do not import older SDK sessions during migration.
        }
    }

    func store(key: String, value: Data) throws {
        switch key {
        case Self.sessionKey: session.withLock { $0 = value }
        case Self.verifierKey: try keychain.store(key: key, value: value)
        default: break
        }
    }

    func remove(key: String) throws {
        switch key {
        case Self.sessionKey: session.withLock { $0 = nil }
        case Self.verifierKey: try keychain.remove(key: key)
        default: break
        }
    }
}

@MainActor
final class PasswordRecovery {
    enum Failure: Error { case linkUnavailable }

    private let code: String
    private let storage = RecoveryStorage()
    private let auth: AuthClient
    private var discarded = false

    private static func makeClient(_ manager: SupabaseManager, storage: RecoveryStorage) -> AuthClient {
        AuthClient(
            url: manager.supabaseURL.appending(path: "auth/v1"),
            headers: ["apikey": manager.supabaseKey, "Authorization": "Bearer \(manager.supabaseKey)"],
            flowType: .pkce,
            storageKey: RecoveryStorage.sessionKey,
            localStorage: storage,
            autoRefreshToken: false
        )
    }

    static func request(email: String, manager: SupabaseManager) async throws {
        let storage = RecoveryStorage()
        // The SDK Keychain adapter throws if no previous request exists.
        if try storage.retrieve(key: RecoveryStorage.verifierKey) != nil {
            try storage.remove(key: RecoveryStorage.verifierKey)
        }
        let client = makeClient(manager, storage: storage)
        do {
            try await client.resetPasswordForEmail(email, redirectTo: URL(string: "justnoise://reset-password"))
        } catch {
            try? storage.remove(key: RecoveryStorage.verifierKey)
            throw error
        }
        guard try storage.retrieve(key: RecoveryStorage.verifierKey) != nil else {
            throw Failure.linkUnavailable
        }
    }

    init(code: String, manager: SupabaseManager) {
        self.code = code
        auth = Self.makeClient(manager, storage: storage)
    }

    func update(password: String) async throws {
        guard !discarded, !code.isEmpty else { throw Failure.linkUnavailable }
        // Only retries on this same form may reuse a successfully exchanged code.
        if auth.currentSession == nil {
            guard try storage.retrieve(key: RecoveryStorage.verifierKey) != nil else {
                throw Failure.linkUnavailable
            }
            do {
                _ = try await auth.exchangeCodeForSession(authCode: code)
            } catch is AuthError {
                throw Failure.linkUnavailable
            }
        }
        guard !discarded else {
            discard()
            throw CancellationError()
        }
        do {
            try await auth.update(user: UserAttributes(password: password))
            discard()
        } catch {
            // A late response after dismissal must not repopulate this flow’s storage.
            if discarded { discard() }
            throw error
        }
    }

    func discard() {
        discarded = true
        // Discard the isolated local session immediately even when offline.
        try? storage.remove(key: RecoveryStorage.sessionKey)
    }
}
