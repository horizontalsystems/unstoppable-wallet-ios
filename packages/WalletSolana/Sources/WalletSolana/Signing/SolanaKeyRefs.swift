import WalletCore

/// The key an account signs with on Solana.
enum SolanaKeyRefs {
    /// m/44'/501'/0'/0' (SLIP-10), the path of `SolanaKit.Signer`, from the seed that honours the account's `bip39Compliant` flag.
    static let account = KeyRef.derived(curve: .ed25519, path: [KeyRef.hardened(44), KeyRef.hardened(501), KeyRef.hardened(0), KeyRef.hardened(0)])

    /// `nil` for an account that cannot sign on Solana.
    static func key(accountType: AccountType) -> KeyRef? {
        switch accountType {
        case .mnemonic: return account
        default: return nil
        }
    }
}
