import WalletCore

/// Thrown by the swap quote builder when the token has no Stellar adapter. A `UserFacingError` with no
/// description, as the USwap provider's own error was: the send screen shows its generic copy, and
/// `Error.smartDescription` renders Foundation's generic description of the error.
enum StellarSwapQuoteError: UserFacingError {
    case noStellarAdapter

    var errorDescription: String? {
        nil
    }
}
