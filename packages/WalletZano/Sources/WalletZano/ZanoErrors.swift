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
    /// The wallet files must be restored from the recovery phrase.
    case seedRequired
    /// The wallet library reported an error.
    case nativeException
    /// The recovery phrase of the wallet is not valid.
    case invalidSeed

    var pluginErrorDescription: PluginErrorDescription {
        switch self {
        case .invalidAmount: return .custom(String(localized: "zano.error.invalid_amount", bundle: .module))
        case .seedRequired: return .custom(String(localized: "zano.error.seed_required", bundle: .module))
        case .nativeException: return .custom(String(localized: "zano.error.native_exception", bundle: .module))
        case .invalidSeed: return .custom(String(localized: "zano.error.invalid_seed", bundle: .module))
        }
    }
}

/// The kit could not confirm the broadcast: the transaction may have been sent.
struct ZanoTransactionMaybeSentError: PluginDescribedError, MaybeSentError, UserFacingError {
    var pluginErrorDescription: PluginErrorDescription {
        .custom(String(localized: "zano.error.transaction_commit_failed", bundle: .module))
    }
}

extension ZanoCoreError: @retroactive ConvertibleError {
    public var convertedError: Error {
        switch self {
        case .transactionCommitFailed: return ZanoTransactionMaybeSentError()
        case .seedRequired: return ZanoWalletError.seedRequired
        case .nativeException: return ZanoWalletError.nativeException
        default: return self
        }
    }
}

extension ZanoKitError: @retroactive ConvertibleError {
    public var convertedError: Error {
        switch self {
        case .invalidSeed: return ZanoWalletError.invalidSeed
        default: return self
        }
    }
}

extension WalletStateError {
    /// The kit's fixed text of a native exception in 0.2.14 (`NativeCall.swift`); its other fixed texts are read from
    /// the kit's own errors.
    private static let nativeExceptionText = "The wallet library reported an error"

    /// What the wallet row shows for a wallet that is not synced. A start error carries the kit's fixed or sanitised
    /// text: the texts of the kit's own errors are shown in this package's words, any other text as it is.
    var zanoMessage: String {
        switch self {
        case let .startError(text?):
            switch text {
            case ZanoCoreError.seedRequired.localizedDescription: return ZanoWalletError.seedRequired.localizedDescription
            case Self.nativeExceptionText: return ZanoWalletError.nativeException.localizedDescription
            case ZanoKitError.invalidSeed.localizedDescription: return ZanoWalletError.invalidSeed.localizedDescription
            default: return text
            }
        default:
            return convertedError.localizedDescription
        }
    }
}
