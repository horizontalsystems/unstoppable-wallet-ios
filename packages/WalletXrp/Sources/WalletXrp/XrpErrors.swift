import WalletCore
import XrpKit

extension XrpKit.NoEndpointAvailable: @retroactive ConvertibleError {
    public var convertedError: Error {
        underlying?.isNoConnection == true ? AppError.noConnection : self
    }
}

/// Thrown by the swap broadcaster when the token has no XRP adapter. A plain `Error`, as the swap send
/// handler's own error was: `Error.smartDescription` renders the case name, "noXrpAdapter".
enum XrpSwapError: Error {
    case noXrpAdapter
}

/// Thrown by the swap quote builder when the token has no XRP adapter. A `UserFacingError` with no
/// description, as the USwap provider's own error was: the send screen shows its generic copy, and
/// `Error.smartDescription` renders Foundation's generic description of the error.
enum XrpSwapQuoteError: Error, UserFacingError {
    case noXrpAdapter

    var errorDescription: String? {
        nil
    }
}
