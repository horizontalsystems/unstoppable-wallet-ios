import WalletCore
import ZanoKit

/// Thrown by the swap broadcaster when the token has no Zano adapter. A plain `Error`, as the swap send handler's own
/// error was: `Error.smartDescription` renders the case name, "noZanoAdapter".
enum ZanoSwapError: Error {
    case noZanoAdapter
}

/// Thrown by the swap quote builder when the token has no Zano adapter. A `UserFacingError` with no description, as
/// the USwap provider's own error was: the send screen shows its generic copy, and `Error.smartDescription` renders
/// Foundation's generic description of the error.
enum ZanoSwapQuoteError: UserFacingError {
    case noZanoAdapter

    var errorDescription: String? {
        nil
    }
}

/// Errors of the Zano kit and adapter, worded in this package's strings rather than the kit's English texts.
enum ZanoWalletError: PluginDescribedError {
    /// The amount is 0, or too large to be sent.
    case invalidAmount
    /// The kit could not confirm the broadcast: the transaction may have been sent.
    case transactionCommitFailed
    /// The wallet files must be restored from the recovery phrase.
    case seedRequired
    /// The wallet library reported an error.
    case nativeException

    var pluginErrorDescription: PluginErrorDescription {
        switch self {
        case .invalidAmount: return .custom(String(localized: "zano.error.invalid_amount", bundle: .module))
        case .transactionCommitFailed: return .custom(String(localized: "zano.error.transaction_commit_failed", bundle: .module))
        case .seedRequired: return .custom(String(localized: "zano.error.seed_required", bundle: .module))
        case .nativeException: return .custom(String(localized: "zano.error.native_exception", bundle: .module))
        }
    }
}

extension ZanoCoreError: @retroactive ConvertibleError {
    public var convertedError: Error {
        switch self {
        case .transactionCommitFailed: return ZanoWalletError.transactionCommitFailed
        case .seedRequired: return ZanoWalletError.seedRequired
        case .nativeException: return ZanoWalletError.nativeException
        default: return self
        }
    }
}
