import Foundation
import MarketKit
import WalletCore
import ZODLSwiftWalletSDK

class ZcashSendHelper {
    static func converted(_ error: Error) -> Error {
        switch error as? ZODLSwiftWalletSDK.ZcashError {
        case .rustProposalInsufficientFunds:
            return ZcashWalletError.insufficientFunds
        case .rustProposalScanRequired:
            return ZcashAppError(reason: .syncRequired)
        case .rustProposalTransactionTooLarge:
            return ZcashAppError(reason: .transactionTooLarge)
        case .rustProposalTransparentMemo:
            return ZcashAppError(reason: .transparentMemo)
        case .rustProposalUnsupportedAddress:
            return ZcashAppError(reason: .unsupportedAddress)
        default:
            return error
        }
    }

    /// The caution of a failed ZEC send or swap proposal: the insufficient-balance one for too little to fund it,
    /// the error's own text otherwise.
    static func caution(transactionError: Error, feeToken: Token) -> CautionNew {
        let title: String
        let text: String

        if case .insufficientFunds? = transactionError as? ZcashWalletError {
            title = "fee_settings.errors.insufficient_balance".localized
            text = "fee_settings.errors.insufficient_balance.info".localized(feeToken.coin.code)
        } else {
            title = "alert.error".localized
            text = transactionError.convertedError.smartDescription
        }

        return CautionNew(title: title, text: text, type: .error)
    }
}
