import CoreNFC
import XCTest
@testable import justnoiseradio

final class ZapScanHelpTests: XCTestCase {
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
}
