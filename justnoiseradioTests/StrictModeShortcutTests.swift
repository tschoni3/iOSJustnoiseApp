import AVFoundation
import XCTest
@testable import justnoiseradio

@MainActor
final class StrictModeShortcutTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testSettingsRowOpensTemplateDirectlyAndDoesNotAssumeAnImport() {
        let action = StrictModeShortcut()
        var flow = SettingsProtectionFlow(check: action)
        XCTAssertEqual(flow.row(hasReturned: false, supportsTemplate: false), .manual)
        XCTAssertEqual(flow.row(hasReturned: false, supportsTemplate: true), .add)
        flow.opened(StrictModeShortcut.templateURL, accepted: false)
        XCTAssertTrue(flow.openFailed)
        XCTAssertEqual(flow.row(hasReturned: false, supportsTemplate: true), .add)
        flow.opened(StrictModeShortcut.templateURL, accepted: true)
        XCTAssertFalse(flow.openFailed)
        XCTAssertEqual(flow.row(hasReturned: false, supportsTemplate: true), .finishSetup)
        flow.opened(StrictModeShortcut.shortcutsURL, accepted: true)
        XCTAssertEqual(flow.row(hasReturned: false, supportsTemplate: true), .finishSetup)
        XCTAssertEqual(action.state, .idle)
        flow.reset()
        XCTAssertEqual(flow.row(hasReturned: false, supportsTemplate: true), .add)
    }

    func testSettingsRowUsesReturnHistoryAndSurfacesAFailedRecheck() {
        let action = StrictModeShortcut()
        var flow = SettingsProtectionFlow(check: action)
        for supportsTemplate in [false, true] {
            XCTAssertEqual(flow.row(hasReturned: true, supportsTemplate: supportsTemplate), .configured)
        }
        XCTAssertEqual(action.state, .idle)
        action.beginTest(now: now)
        action.returnedToGuide()
        XCTAssertEqual(flow.row(hasReturned: true, supportsTemplate: true), .finishSetup)
        XCTAssertEqual(flow.row(hasReturned: true, supportsTemplate: false), .manual)
        flow.reset()
        XCTAssertEqual(action.state, .idle)
    }

    func testTemplateUsesAnApplePreviewAndFollowOpensShortcutsWithoutEditing() throws {
        let link = StrictModeShortcut.templateURL
        XCTAssertEqual(link.scheme, "https")
        XCTAssertEqual(link.host, "www.icloud.com")
        XCTAssertEqual(link.pathComponents.dropLast(), ["/", "shortcuts"])
        XCTAssertEqual(link.lastPathComponent.count, 32)
        XCTAssertTrue(link.lastPathComponent.allSatisfy(\.isHexDigit))
        XCTAssertNil(link.query)
        XCTAssertNil(link.fragment)
        XCTAssertEqual(StrictModeShortcut.shortcutsURL.absoluteString, "shortcuts://")
    }

    func testOnlyActiveStrictSessionCanRedirectWithoutTest() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let action = StrictModeShortcut()
        for enabled in [false, true] {
            for active in [false, true] {
                for allowed in [false, true] {
                    defaults.set(enabled, forKey: SharedKeys.strictModeKey)
                    defaults.set(active, forKey: SharedKeys.isAppsBlockedKey)
                    defaults.removeObject(forKey: StrictModeShortcut.lastReturnKey)
                    var didOpen = false
                    try await action.run(in: defaults, now: now, canReturn: allowed) { didOpen = true }
                    XCTAssertEqual(didOpen, enabled && active && allowed)
                    XCTAssertEqual(defaults.double(forKey: StrictModeShortcut.lastReturnKey),
                                   didOpen ? now.timeIntervalSince1970 : 0)
                }
            }
        }
        defaults.set(true, forKey: SharedKeys.accountDeletionQuiescenceKey)
        try await action.run(in: defaults, canReturn: true) { XCTFail("Account cleanup must not redirect") }
    }

    func testSetupOnlyReturnsOnceWithoutStartingSession() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: SharedKeys.strictModeKey)
        let action = StrictModeShortcut()
        action.beginTest(now: now)
        var calls = 0
        try await action.run(in: defaults, now: now, canReturn: true) {
            action.returnedToGuide()
            calls += 1
        }
        XCTAssertEqual(action.state, .passed)
        XCTAssertEqual(SettingsProtectionFlow(check: action).row(hasReturned: false, supportsTemplate: true), .configured)
        try await action.run(in: defaults, now: now, canReturn: true) { calls += 1 }
        XCTAssertEqual(calls, 1)
        XCTAssertFalse(StrictMode.sessionRunning(in: defaults))
        XCTAssertNil(defaults.object(forKey: SharedKeys.sessionStartKey))
    }

    func testReopeningGuideDoesNotInheritAnInFlightTest() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: SharedKeys.strictModeKey)
        let action = StrictModeShortcut()
        action.beginTest(now: now)
        try await action.run(in: defaults, now: now, canReturn: true) {
            XCTAssertEqual(action.state, .returning)
            action.close()
            XCTAssertEqual(action.state, .idle)
            action.beginTest(now: now)
        }
        XCTAssertEqual(action.state, .waiting)
        action.returnedToGuide()
        XCTAssertEqual(action.state, .missed)
        try await action.run(in: defaults, now: now, canReturn: true) {
            XCTFail("Returning manually must disarm the second test")
        }
    }

    func testClosingExpiringOrMissingTestDoesNotRedirect() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let action = StrictModeShortcut()
        defaults.set(true, forKey: SharedKeys.strictModeKey)
        for offset in [-1.0, 20, 1000] {
            action.beginTest(now: now)
            try await action.run(in: defaults, now: now.addingTimeInterval(offset), canReturn: true) {
                XCTFail("Expired test")
            }
        }
        action.beginTest(now: now)
        action.close()
        try await action.run(in: defaults, now: now, canReturn: true) { XCTFail("Closed guide") }
        action.beginTest(now: now)
        action.returnedToGuide()
        XCTAssertEqual(action.state, .missed)
        try await action.run(in: defaults, now: now, canReturn: true) { XCTFail("Manual return") }
        action.beginTest(now: now)
        try await action.run(in: defaults, now: now, canReturn: false) { XCTFail("No transition available") }
        XCTAssertEqual(action.state, .unavailable)
        action.beginTest(now: now)
        do {
            try await action.run(in: defaults, now: now, canReturn: true) { throw CancellationError() }
            XCTFail("Expected failure")
        } catch is CancellationError {}
        XCTAssertEqual(action.state, .unavailable)
        XCTAssertNil(defaults.object(forKey: StrictModeShortcut.lastReturnKey))
    }

    func testBundledTutorialsArePlayableAndSilent() async throws {
        for name in ["StrictModeTutorial", "StrictModeTutorial27"] {
            let url = try XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "mp4"))
            let asset = AVURLAsset(url: url)
            let (playable, duration) = try await asset.load(.isPlayable, .duration)
            XCTAssertTrue(playable)
            XCTAssertEqual(duration.seconds, name == "StrictModeTutorial27" ? 6 : 21, accuracy: 0.1)
            let audio = try await asset.loadTracks(withMediaType: .audio)
            XCTAssertTrue(audio.isEmpty)
            let generator = AVAssetImageGenerator(asset: asset)
            for fraction in [0.0, 0.5, 0.95] {
                let frame = try await generator.image(at: CMTimeMultiplyByFloat64(duration, multiplier: fraction))
                XCTAssertEqual(frame.image.width, 800)
                XCTAssertEqual(frame.image.height, 800)
            }
        }
    }
}
