import Foundation
import NearKit
import Testing
@testable import WalletCore
@testable import WalletNear

/// NearKit throws NoEndpointAvailable over the last transport error once every node has failed; a lost
/// connection under it reads as "no internet", anything else stays the kit's error.
struct NearNoEndpointAvailableTests {
    @Test func nearLostConnectionIsNoConnection() {
        let error = NearKit.NoEndpointAvailable(underlying: URLError(.notConnectedToInternet))

        guard case .noConnection? = error.convertedError as? AppError else {
            Issue.record("expected no connection, got \(error.convertedError)")
            return
        }
    }

    @Test func otherFailuresKeepTheKitsError() {
        #expect(NearKit.NoEndpointAvailable(underlying: nil).convertedError is NearKit.NoEndpointAvailable)
    }
}
