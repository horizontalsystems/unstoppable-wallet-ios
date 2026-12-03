import WalletCore

/// Thrown by the swap broadcaster when the token has no TON adapter or the executable cannot be sent. A plain
/// `Error`, as the swap send handler's own error was: `Error.smartDescription` renders the case name,
/// "noTonAdapter" or "invalidTransactionData".
enum TonSwapError: Error {
    case noTonAdapter
    case invalidTransactionData
}

/// Thrown by the swap quote builder when there is no active account or the token has no TON adapter. A
/// `UserFacingError` with no description, as the USwap provider's own error was: the send screen shows its generic
/// copy, and `Error.smartDescription` renders Foundation's generic description of the error.
enum TonSwapQuoteError: UserFacingError {
    case noTonAdapter

    var errorDescription: String? {
        nil
    }
}
