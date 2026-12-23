import Foundation
import Testing
import TronKit
@testable import WalletCore

/// Which failures of a vault deposit may be retried: only those thrown before the broadcast.
struct TronSwapBroadcasterTests {
    @Test func errorsBeforeTheBroadcastAreRethrownUnchanged() {
        let errors: [Error] = [
            TronKit.Kit.SendError.abnormalSend,
            TronKit.Kit.SendVerificationError.memoMismatch,
            TronKitWrapper.SignerError.signerNotSupported,
        ]

        for error in errors {
            let mapped = TronSwapBroadcaster.vaultDepositError(error)
            #expect(type(of: mapped) == type(of: error))
            #expect(!mapped.isMaybeSent)
        }
    }

    @Test func anyOtherErrorMayFollowTheBroadcast() throws {
        let timeout = TronSwapBroadcaster.vaultDepositError(URLError(.timedOut))
        #expect(timeout.isMaybeSent)
        #expect(try #require(timeout as? TronTransactionMaybeSentError).underlying is URLError)

        #expect(TronSwapBroadcaster.vaultDepositError(CancellationError()).isMaybeSent)
    }
}
