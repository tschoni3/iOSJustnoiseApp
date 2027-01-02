import CoreNFC
import XCTest
@testable import justnoiseradio

final class ZapScanHelpTests: XCTestCase {
    private final class ScanModel: NFCViewModel {
        var stopCount = 0
        override func saveSelectedMode() {}
        @MainActor override func unblockApplications() { stopCount += 1 }
    }

    @MainActor
    func testAcceptedStartScanCannotStopAScheduleThatStartedDuringRead() {
        let model = ScanModel()
        model.selectedMode = Mode(name: "Focus")
        model.scanningPurpose = .sessionToggle
        // The schedule monitor has started blocking and Home has mirrored it.
        model.isAppsBlocked = true
        model.toggleAppBlocking()
        XCTAssertEqual(model.stopCount, 0)
        XCTAssertTrue(model.isAppsBlocked)
        XCTAssertNil(model.consumeScannedStopID())
    }

    func testScanHelpMatchesRecoverableErrors() {
        XCTAssertEqual(ZapScanHelp(.nfcSessionFailed(description: "Timed out")), .read)
        XCTAssertEqual(ZapScanHelp(.invalidNFCTag), .oneZap)
        XCTAssertEqual(ZapScanHelp(.unauthorizedNFCTag), .unrecognized)
        XCTAssertNil(ZapScanHelp(.nfcNotAvailable))
        XCTAssertNil(ZapScanHelp(.invalidModeSelection))
        XCTAssertNil(ZapScanHelp(.alreadyActivated))
    }

    func testCancelStaysSilentButTimeoutOffersHelp() {
        XCTAssertFalse(ZapScanHelp.shouldReportInvalidation(NFCReaderError(.readerSessionInvalidationErrorUserCanceled)))
        XCTAssertTrue(ZapScanHelp.shouldReportInvalidation(NFCReaderError(.readerSessionInvalidationErrorSessionTimeout)))
    }

    func testRetryAfterFailedStartRequiresSameIdleMode() {
        let mode = UUID()
        let target = ZapScanTarget.start(mode)
        XCTAssertTrue(target.matches(blocked: false, sharedBlocked: false, modeID: mode, started: nil, sharedStart: nil))
        XCTAssertFalse(target.matches(blocked: false, sharedBlocked: false, modeID: UUID(), started: nil, sharedStart: nil))
        XCTAssertFalse(target.matches(blocked: false, sharedBlocked: true, modeID: mode, started: nil, sharedStart: Date()))
        XCTAssertFalse(target.matches(blocked: true, sharedBlocked: true, modeID: mode, started: Date(), sharedStart: Date()))
    }

    func testRetryAfterFailedStopCannotToggleAReplacementSession() {
        let original = Date(), next = original.addingTimeInterval(30)
        let target = ZapScanTarget.stop(original)
        XCTAssertTrue(target.matches(blocked: true, sharedBlocked: true, modeID: nil, started: original, sharedStart: original))
        XCTAssertFalse(target.matches(blocked: true, sharedBlocked: true, modeID: nil, started: original, sharedStart: next))
        XCTAssertFalse(target.matches(blocked: true, sharedBlocked: true, modeID: nil, started: next, sharedStart: next))
        XCTAssertFalse(target.matches(blocked: false, sharedBlocked: false, modeID: nil, started: nil, sharedStart: nil))
    }

    func testStopChecksModeAndBothSessionIDsWhenTimerIsUnavailable() {
        let mode = UUID(), id = UUID().uuidString
        let target = ZapScanTarget.stop(nil, mode: mode, session: id)
        func matches(_ selected: UUID, _ local: String?, _ shared: String?) -> Bool {
            target.matches(blocked: true, sharedBlocked: true, modeID: selected, started: nil,
                           sharedStart: nil, sessionID: local, sharedSessionID: shared)
        }
        XCTAssertTrue(matches(mode, id, id))
        XCTAssertFalse(matches(UUID(), id, id))
        XCTAssertFalse(matches(mode, nil, id))
        XCTAssertFalse(matches(mode, id, UUID().uuidString))
        XCTAssertFalse(matches(mode, nil, nil))
    }
}
