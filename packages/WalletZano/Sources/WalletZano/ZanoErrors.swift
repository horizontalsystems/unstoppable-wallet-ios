import WalletCore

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
