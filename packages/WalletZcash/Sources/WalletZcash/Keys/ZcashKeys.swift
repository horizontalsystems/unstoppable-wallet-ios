import WalletCore

/// The keys of a Zcash wallet the host shows.
public enum ZcashKeys {
    /// The unified full viewing key of the wallet behind `accountType`: the stored one for a viewing-key account,
    /// derived from the seed for a mnemonic account, nil for any other account type or when the derivation fails.
    /// A viewing key shows balances and transactions and cannot spend. Deriving runs for a noticeable time: call it
    /// off the main thread.
    ///
    /// The key reveals the wallet's whole balance and transaction history: never log it, and use it only for the
    /// viewing-key screen.
    public static func unifiedFullViewingKey(accountType: AccountType) -> String? {
        ZcashAdapter.unifiedFullViewingKey(accountType: accountType)
    }
}
