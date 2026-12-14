import BitcoinCore
import Foundation
import Testing
@testable import WalletCore
import ZODLSwiftWalletSDK

struct ZcashSendHelperTests {
    @Test func proposalErrorsAddedIn81MapToAppErrors() {
        let cases: [(ZODLSwiftWalletSDK.ZcashError, AppError.ZcashError)] = [
            (.rustProposalTransactionTooLarge, .transactionTooLarge),
            (.rustProposalTransparentMemo, .transparentMemo),
            (.rustProposalUnsupportedAddress, .unsupportedAddress),
            (.rustProposalScanRequired, .syncRequired),
        ]
        for (sdkError, expected) in cases {
            guard case let .zcash(reason) = ZcashSendHelper.converted(sdkError) as? AppError, reason == expected else {
                Issue.record("\(sdkError) mapped to \(ZcashSendHelper.converted(sdkError))")
                continue
            }
            #expect(AppError.zcash(reason: reason).errorDescription?.isEmpty == false)
        }
    }

    @Test func insufficientFundsMapsToNotEnough() {
        let converted = ZcashSendHelper.converted(ZODLSwiftWalletSDK.ZcashError.rustProposalInsufficientFunds(Zatoshi(1), Zatoshi(2)))
        guard case BitcoinCoreErrors.SendValueErrors.notEnough = converted else {
            Issue.record("got \(converted)")
            return
        }
    }
}
