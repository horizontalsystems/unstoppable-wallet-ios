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
        case .rustProposalTransactionTooLarge, .rustProposalShieldedActionLimitExceeded:
            return ZcashAppError(reason: .transactionTooLarge)
        case .rustProposalTransparentMemo:
            return ZcashAppError(reason: .transparentMemo)
        case .rustProposalUnsupportedAddress:
            return ZcashAppError(reason: .unsupportedAddress)
        case let .rustProposeTransfer(rustError), let .rustProposeTransferFromURI(rustError):
            // A recipient none of whose receivers this wallet can pay yet, such as a post-quantum address
            // before the upgrade that allows it
            return rustError.kind == .noSupportedReceivers ? ZcashAppError(reason: .unsupportedAddress) : error
        default:
            return error
        }
    }

    /// A shielding proposal fails with one error case whatever the cause. From SDK 9.0.0 it fails while the scan
    /// is behind the chain tip and goes ahead once the scan catches up: only then it reads as "sync required".
    static func convertedShielding(_ error: Error, isScanBehind: Bool) -> Error {
        if isScanBehind, case .rustShieldFunds? = error as? ZODLSwiftWalletSDK.ZcashError {
            return ZcashAppError(reason: .syncRequired)
        }
        return converted(error)
    }

    /// Creating a transaction without the wallet's seed fails when the proposal spends post-quantum coins; nothing
    /// is stored. The shielded funds alone do not cover the payment.
    static func isQuantumSafeSeedRequired(_ error: Error) -> Bool {
        if case .rustCreateToAddressQuantumSafeSeedRequired? = error as? ZODLSwiftWalletSDK.ZcashError {
            return true
        }
        return false
    }

    /// Shown on the confirmation of a payment that spends post-quantum funds.
    static var publicFundsCaution: CautionNew {
        CautionNew(
            title: String(localized: "send.zcash.public_funds.title", bundle: .module),
            text: String(localized: "send.zcash.public_funds.text", bundle: .module),
            type: .warning
        )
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
