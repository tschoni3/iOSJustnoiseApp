import CoreNFC
import Foundation

/// A read or retry is only valid for the action the user originally requested.
/// A schedule can start (or replace a running session) while a reader sheet is up.
enum ZapScanTarget: Equatable {
    case start(UUID)
    case stop(Date?, mode: UUID? = nil, session: String? = nil)

    func matches(blocked: Bool, sharedBlocked: Bool, modeID: UUID?, started: Date?, sharedStart: Date?,
                 sessionID: String? = nil, sharedSessionID: String? = nil) -> Bool {
        guard blocked == sharedBlocked else { return false }
        switch self {
        case .start(let id):
            return !blocked && modeID == id
        case .stop(let date, let mode, let session):
            return blocked && mode == modeID && date == started && date == sharedStart
                && session == sessionID && session == sharedSessionID
        }
    }
}

enum ZapScanHelp: Equatable {
    case read, oneZap, unrecognized

    static func shouldReportInvalidation(_ error: Error) -> Bool {
        (error as? NFCReaderError)?.code != .readerSessionInvalidationErrorUserCanceled
    }

    init?(_ error: AppError) {
        switch error {
        case .nfcSessionFailed: self = .read
        case .invalidNFCTag: self = .oneZap
        case .unauthorizedNFCTag: self = .unrecognized
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .read: "Couldn’t read your Zap"
        case .oneZap: "Scan one Zap at a time"
        case .unrecognized: "Zap not recognized"
        }
    }

    var message: String {
        switch self {
        case .read:
            "Hold the top edge of your iPhone against the Zap and keep it still. If you use a thick case, try removing it."
        case .oneZap:
            "Move other cards and tags away. Hold the top edge of your iPhone against one JustNoise Zap."
        case .unrecognized:
            "Use a registered JustNoise Zap. Keep other cards away from the top of your iPhone."
        }
    }
}
