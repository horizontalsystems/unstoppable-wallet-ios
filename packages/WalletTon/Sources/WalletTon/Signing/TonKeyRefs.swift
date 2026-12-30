import WalletCore

/// The key an account signs with on TON.
enum TonKeyRefs {
    /// m/44'/607'/0' (SLIP-10), from the seed that honours the account's `bip39Compliant` flag.
    static let account = KeyRef.derived(curve: .ed25519, path: [KeyRef.hardened(44), KeyRef.hardened(607), KeyRef.hardened(0)])

    /// `nil` for an account that cannot sign on TON.
    static func key(accountType: AccountType) -> KeyRef? {
        switch accountType {
        case .mnemonic: return account
        default: return nil
        }
    }
}
