import Foundation
import MarketKit
import StellarKit
import Testing
@testable import WalletCore
@testable import WalletStellar

/// Android send v2 parity on the confirmation: a refusal that needs new input shows a disabled
/// Send (a custom button title); every other error leaves the title empty, so Refresh stays.
struct StellarSendButtonTests {
    @Test func stellarBelowMinimumFirstDepositDisablesSend() {
        #expect(stellarTitle(StellarSendHelper.TransactionError.belowMinimumFirstDeposit(minimum: 1)) == "button.send".localized)
    }

    @Test func stellarRefreshableErrorsKeepRefresh() {
        #expect(stellarTitle(StellarSendHelper.TransactionError.insufficientStellarBalance(balance: 1)) == nil)
        #expect(stellarTitle(StellarSendHelper.TransactionError.noTrustline) == nil)
        #expect(stellarTitle(StubError.network) == nil)
        #expect(stellarTitle(nil) == nil)
    }
}

extension StellarSendButtonTests {
    private func stellarTitle(_ error: Error?) -> String? {
        StellarSendHandler.SendData(
            token: Self.xlmToken,
            data: .payment(asset: .native, amount: 1, accountId: "GDESTINATION"),
            memo: nil,
            fee: 0.0001,
            transactionError: error,
            operations: nil
        ).customSendButtonTitle
    }

    private static let xlmToken = Token(
        coin: Coin(uid: "stellar", name: "Stellar", code: "XLM"),
        blockchain: Blockchain(type: .stellar, name: "Stellar", explorerUrl: nil),
        type: .native,
        decimals: 7
    )

    enum StubError: Error {
        case network
    }
}
