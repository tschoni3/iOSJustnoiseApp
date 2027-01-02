#if JN_FIRST_SESSION_REVIEW
import XCTest
@testable import justnoiseradio

final class ReviewPairingTests: XCTestCase {
    @MainActor
    func testEveryReviewStartsWithItsOwnUnhydratedReader() {
        let installed = NFCViewModel()
        installed.isActivated = true
        let first = NFCViewModel.pairingReview()
        XCTAssertFalse(installed.isPairingReview)
        XCTAssertTrue(first.isPairingReview)
        XCTAssertFalse(first.isActivated)
        XCTAssertFalse(first.isHydrated)
        XCTAssertNil(first.historyOwner)
        XCTAssertNil(first.selectedMode)

        first.isActivated = true
        first.cancelPairingReview()
        let second = NFCViewModel.pairingReview()
        XCTAssertFalse(second.isActivated)
        XCTAssertTrue(installed.isActivated)
    }

    @MainActor
    func testReviewReaderCannotStartOrStopSessions() {
        let reader = NFCViewModel.pairingReview()
        reader.isActivated = true
        reader.startScanning(purpose: .sessionToggle)
        XCTAssertNil(reader.activeAlert)
        XCTAssertNil(reader.scanningPurpose)
        XCTAssertFalse(reader.scanningZap)
        XCTAssertFalse(reader.isAppsBlocked)
    }
}
#endif
