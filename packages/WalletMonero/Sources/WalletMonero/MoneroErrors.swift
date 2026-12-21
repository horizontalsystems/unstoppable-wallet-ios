import MoneroKit
import WalletCore

/// Thrown by the swap broadcaster when the token has no Monero adapter. A plain `Error`, as the swap send handler's own
/// error was: `Error.smartDescription` renders the case name, "noMoneroAdapter".
enum MoneroSwapError: Error {
    case noMoneroAdapter
}

/// Thrown by the swap quote builder when the token has no Monero adapter. A `UserFacingError` with no description, as
/// the USwap provider's own error was: the send screen shows its generic copy, and `Error.smartDescription` renders
/// Foundation's generic description of the error.
enum MoneroSwapQuoteError: UserFacingError {
    case noMoneroAdapter

    var errorDescription: String? {
        nil
    }
}

/// Errors of the Monero kit and adapter, worded in this package's strings rather than the kit's English texts.
enum MoneroWalletError: PluginDescribedError {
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
        case .invalidAmount: return .custom(String(localized: "monero.error.invalid_amount", bundle: .module))
        case .transactionCommitFailed: return .custom(String(localized: "monero.error.transaction_commit_failed", bundle: .module))
        case .seedRequired: return .custom(String(localized: "monero.error.seed_required", bundle: .module))
        case .nativeException: return .custom(String(localized: "monero.error.native_exception", bundle: .module))
        }
    }
}

extension MoneroCoreError: @retroactive ConvertibleError {
    public var convertedError: Error {
        switch self {
        case .transactionCommitFailed: return MoneroWalletError.transactionCommitFailed
        case .seedRequired: return MoneroWalletError.seedRequired
        case .nativeException: return MoneroWalletError.nativeException
        default: return self
        }
    }
}
