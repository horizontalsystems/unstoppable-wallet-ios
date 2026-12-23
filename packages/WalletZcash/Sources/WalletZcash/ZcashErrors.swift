import Foundation
import WalletCore

/// The errors of the Zcash wallet, in the case order `AppError.ZcashError` had. Thrown bare, a case is a plain `Error`,
/// as `AppError.ZcashError`'s cases were: `Error.smartDescription` renders its name. Wrapped in `ZcashAppError`, it
/// reads as the text `AppError.zcash(reason:)` gave. Not named `ZcashError`: the Zcash SDK declares that name.
enum ZcashWalletError: Error {
    case sendToSelf
    case cantCreateKeys
    case noAccountId
    case noReceiveAddress
    case notEnough
    case seedRequired
    case sendInProgress
    case migrationFailed
    case syncStalled
    case syncRequired
    case transactionTooLarge
    case transparentMemo
    case unsupportedAddress
    case saplingDepositsClosed
    /// The SDK found too little to fund a proposal: shown as the insufficient-balance caution (`ZcashSendHelper.caution`).
    case insufficientFunds
}

/// A `ZcashWalletError` shown to the user, with the texts `AppError.zcash(reason:)` had; the generic ones in the host's
/// words.
struct ZcashAppError: PluginDescribedError {
    let reason: ZcashWalletError

    var pluginErrorDescription: PluginErrorDescription {
        switch reason {
        case .sendToSelf: return .sendToSelf
        case .noAccountId, .noReceiveAddress: return .invalidAddress
        case .notEnough, .insufficientFunds: return .insufficientBalance
        case .seedRequired, .cantCreateKeys: return .custom("Seed Required")
        case .sendInProgress: return .sendInProgress
        case .migrationFailed: return .custom(String(localized: "error.zcash.migration_failed", bundle: .module))
        case .syncStalled: return .custom(String(localized: "error.zcash.sync_stalled", bundle: .module))
        case .syncRequired: return .custom(String(localized: "error.zcash.sync_required", bundle: .module))
        case .transactionTooLarge: return .custom(String(localized: "error.zcash.transaction_too_large", bundle: .module))
        case .transparentMemo: return .custom(String(localized: "error.zcash.transparent_memo", bundle: .module))
        case .unsupportedAddress: return .custom(String(localized: "error.zcash.unsupported_address", bundle: .module))
        case .saplingDepositsClosed: return .custom(String(localized: "error.zcash.sapling_deposits_closed", bundle: .module))
        }
    }
}
