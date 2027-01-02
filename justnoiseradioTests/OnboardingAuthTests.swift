import XCTest
@testable import justnoiseradio

final class OnboardingAuthTests: XCTestCase {
    func testSignInAndSettingsUsePublishedPolicyURLs() {
        XCTAssertEqual(HelpLink.terms.absoluteString, "https://justnoise.shop/policies/terms-of-service")
        XCTAssertEqual(HelpLink.privacy.absoluteString, "https://justnoise.shop/policies/privacy-policy")
    }

    func testReturningUsersEnterLoginWithoutPairingConfirmation() {
        XCTAssertEqual(AccountStep.entry(isInitialSetup: true), .connected)
        XCTAssertEqual(AccountStep.entry(isInitialSetup: false), .login)
    }

    func testEmailAndPasswordPreserveExistingClientValidation() {
        XCTAssertTrue("test+name@example.org".isValidEmail)
        XCTAssertFalse("test@".isValidEmail)
        XCTAssertFalse("   ".isValidEmail)
        XCTAssertFalse("short".isStrongPassword)
        XCTAssertTrue("123456".isStrongPassword)
    }

    func testRecoverySessionIsPrivateToTheCurrentForm() throws {
        // No real keychain or network calls. Only the SDK verifier key uses storage.
        let first = RecoveryStorage()
        let other = RecoveryStorage()
        let data = Data("synthetic-session".utf8)
        try first.store(key: RecoveryStorage.sessionKey, value: data)

        XCTAssertEqual(try first.retrieve(key: RecoveryStorage.sessionKey), data)
        XCTAssertNil(try other.retrieve(key: RecoveryStorage.sessionKey))
        try first.remove(key: RecoveryStorage.sessionKey)
        XCTAssertNil(try first.retrieve(key: RecoveryStorage.sessionKey))
    }

    func testRecoveryNeverImportsAnExistingAppSessionDuringSDKMigration() throws {
        let storage = RecoveryStorage()
        try storage.store(key: "supabase.session", value: Data("legacy".utf8))
        XCTAssertNil(try storage.retrieve(key: "supabase.session"))
        XCTAssertNil(try storage.retrieve(key: RecoveryStorage.sessionKey))
    }
}
