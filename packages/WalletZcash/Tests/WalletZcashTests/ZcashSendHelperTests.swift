import Foundation
import Testing
@testable import WalletCore
@testable import WalletZcash
import ZODLSwiftWalletSDK

struct ZcashSendHelperTests {
    @Test func proposalErrorsAddedIn81MapToAppErrors() {
        let cases: [(ZODLSwiftWalletSDK.ZcashError, ZcashWalletError)] = [
            (.rustProposalTransactionTooLarge, .transactionTooLarge),
            (.rustProposalTransparentMemo, .transparentMemo),
            (.rustProposalUnsupportedAddress, .unsupportedAddress),
            (.rustProposalScanRequired, .syncRequired),
        ]
        for (sdkError, expected) in cases {
            guard let error = ZcashSendHelper.converted(sdkError) as? ZcashAppError, error.reason == expected else {
                Issue.record("\(sdkError) mapped to \(ZcashSendHelper.converted(sdkError))")
                continue
            }
            #expect(error.errorDescription?.isEmpty == false)
        }
    }

    @Test func insufficientFundsMapsToInsufficientFunds() {
        let converted = ZcashSendHelper.converted(ZODLSwiftWalletSDK.ZcashError.rustProposalInsufficientFunds(Zatoshi(1), Zatoshi(2)))
        guard case .insufficientFunds? = converted as? ZcashWalletError else {
            Issue.record("got \(converted)")
            return
        }
    }
}
