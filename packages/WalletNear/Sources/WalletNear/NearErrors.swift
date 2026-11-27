import NearKit
import WalletCore

/// Thrown by the swap broadcaster when the token has no NEAR adapter. A plain `Error`, as the swap send
/// handler's own error was: `Error.smartDescription` renders the case name, "noNearAdapter".
enum NearSwapError: Error {
    case noNearAdapter
}

/// Thrown by the swap quote builder when the token has no NEAR adapter. A `UserFacingError` with no
/// description, as the USwap provider's own error was: the send screen shows its generic copy, and
/// `Error.smartDescription` renders Foundation's generic description of the error.
enum NearSwapQuoteError: Error, UserFacingError {
    case noNearAdapter

    var errorDescription: String? {
        nil
    }
}

extension NearKit.NoEndpointAvailable: @retroactive ConvertibleError {
    public var convertedError: Error {
        underlying?.isNoConnection == true ? AppError.noConnection : self
    }
}
