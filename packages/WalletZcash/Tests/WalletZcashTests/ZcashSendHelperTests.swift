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

    // MARK: - SDK 9.0.0

    @Test func aTransactionOverAnActionLimitReadsAsTooLarge() {
        guard let error = ZcashSendHelper.converted(ZODLSwiftWalletSDK.ZcashError.rustProposalShieldedActionLimitExceeded) as? ZcashAppError else {
            Issue.record("not converted")
            return
        }
        #expect(error.reason == .transactionTooLarge)
    }

    @Test func aShieldingRefusedWhileTheScanIsBehindAsksToSync() {
        let refusal = ZODLSwiftWalletSDK.ZcashError.rustShieldFunds("x")

        let behind = ZcashSendHelper.convertedShielding(refusal, isScanBehind: true) as? ZcashAppError
        #expect(behind?.reason == .syncRequired)

        // the same case reports other causes too: with the scan at the tip it stays what it is
        #expect(ZcashSendHelper.convertedShielding(refusal, isScanBehind: false) as? ZODLSwiftWalletSDK.ZcashError == refusal)
    }

    @Test func aShieldingErrorOfTheProposalKindKeepsItsConversion() {
        let converted = ZcashSendHelper.convertedShielding(ZODLSwiftWalletSDK.ZcashError.rustProposalScanRequired, isScanBehind: false) as? ZcashAppError
        #expect(converted?.reason == .syncRequired)
    }

    @Test func onlyTheSeedRefusalMeansPostQuantumCoins() {
        #expect(ZcashSendHelper.isQuantumSafeSeedRequired(ZODLSwiftWalletSDK.ZcashError.rustCreateToAddressQuantumSafeSeedRequired))
        #expect(!ZcashSendHelper.isQuantumSafeSeedRequired(ZODLSwiftWalletSDK.ZcashError.rustProposalScanRequired))
        #expect(!ZcashSendHelper.isQuantumSafeSeedRequired(AppError.unknownError))
    }
}
