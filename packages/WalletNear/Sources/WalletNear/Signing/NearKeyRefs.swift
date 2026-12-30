import WalletCore

/// The key an account signs with on NEAR.
enum NearKeyRefs {
    /// m/44'/397'/0' (SLIP-10), the path of `NearKit.Signer`, from the seed that honours the account's `bip39Compliant` flag.
    static let account = KeyRef.derived(curve: .ed25519, path: [KeyRef.hardened(44), KeyRef.hardened(397), KeyRef.hardened(0)])

    /// `nil` for an account that cannot sign on NEAR.
    static func key(accountType: AccountType) -> KeyRef? {
        switch accountType {
        case .mnemonic: return account
        default: return nil
        }
    }
}
