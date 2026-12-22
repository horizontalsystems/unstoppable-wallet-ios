import WalletCore

/// The keys of the Monero wallet behind an account type, for the host's key screens. Any thread.
public enum MoneroKeys {
    /// The public spend or view key of the wallet behind `accountType`. Empty for an account type that has no Monero
    /// wallet, and when the kit cannot derive the key.
    public static func publicKey(accountType: AccountType, spendKey: Bool) -> String {
        MoneroAdapter.key(accountType: accountType, privateKey: false, spendKey: spendKey)
    }

    /// The private spend or view key of the wallet behind `accountType`: secret key material, meant only for the
    /// host's private keys screen. Empty for an account type that has no Monero wallet, and when the kit cannot derive
    /// the key.
    public static func privateKey(accountType: AccountType, spendKey: Bool) -> String {
        MoneroAdapter.key(accountType: accountType, privateKey: true, spendKey: spendKey)
    }
}
