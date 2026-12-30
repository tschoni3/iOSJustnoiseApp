// SuperbaseManager.swift

import Foundation
import Supabase

class SupabaseManager: ObservableObject {
    static let shared = SupabaseManager()
    
    let client: SupabaseClient
    let supabaseURL: URL
    let supabaseKey: String
    
    private init() {
        // Replace these with your actual Supabase project URL and Key
        self.supabaseURL = URL(string: "https://zusnyjctxdnnxghpbhki.supabase.co")!
        self.supabaseKey = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Inp1c255amN0eGRubnhnaHBiaGtpIiwicm9sZSI6ImFub24iLCJpYXQiOjE3Mzg3NDczMDQsImV4cCI6MjA1NDMyMzMwNH0.3WP_jwfBagzxc9qGle68bPWL47ePA_dXaWsXG1lT1No"
        client = SupabaseClient(supabaseURL: self.supabaseURL, supabaseKey: self.supabaseKey)
    }
}

// MARK: - SupabaseManager Extensions
extension SupabaseManager {
    func signOut() async throws {
        try await client.auth.signOut()
    }
}

// MARK: - Helpers for deletion flow (append to SupabaseManager.swift)
extension SupabaseManager {
    /// Keep the remote deletion token and the local cleanup target on the same account.
    func currentAccessToken(for accountID: UUID) async -> String? {
        let session = (try? await client.auth.session) ?? client.auth.currentSession
        guard let session, session.user.id == accountID else { return nil }
        return session.accessToken
    }

    /// Centralized Edge Function URL
    var deleteAccountFunctionURL: URL {
        URL(string: "https://zusnyjctxdnnxghpbhki.supabase.co/functions/v1/delete-account")!
    }
}
