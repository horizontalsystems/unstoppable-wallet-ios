import Alamofire
import Foundation
import Testing
@testable import WalletCore
@testable import WalletXrp
import XrpKit

/// XrpKit throws NoEndpointAvailable over the last transport error once every node has failed; a lost
/// connection under it reads as "no internet", anything else stays the kit's error.
struct NoEndpointAvailableConvertedErrorTests {
    @Test func xrpLostConnectionWrappedByAlamofireIsNoConnection() {
        let error = XrpKit.NoEndpointAvailable(underlying: AFError.sessionTaskFailed(error: URLError(.networkConnectionLost)))

        guard case .noConnection? = error.convertedError as? AppError else {
            Issue.record("expected no connection, got \(error.convertedError)")
            return
        }
    }

    @Test func otherFailuresKeepTheKitsError() {
        #expect(XrpKit.NoEndpointAvailable(underlying: URLError(.badServerResponse)).convertedError is XrpKit.NoEndpointAvailable)
    }
}
