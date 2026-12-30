import WalletCore

/// The key an account signs with on Stellar.
enum StellarKeyRefs {
    /// m/44'/148'/0' (SEP-5, SLIP-10), the path of the Stellar SDK's `WalletUtils`, which always uses the standard BIP39 seed,
    /// whatever the account's `bip39Compliant` flag.
    static let mnemonicAccount = KeyRef.derived(curve: .ed25519, path: [KeyRef.hardened(44), KeyRef.hardened(148), KeyRef.hardened(0)], seed: .bip39Standard)

    /// The key of an account that stores a Stellar secret seed.
    static let secretKeyAccount = KeyRef(curve: .ed25519, source: .accountKey)

    /// `nil` for an account that cannot sign on Stellar.
    static func key(accountType: AccountType) -> KeyRef? {
        switch accountType {
        case .mnemonic: return mnemonicAccount
        case .stellarSecretKey: return secretKeyAccount
        default: return nil
        }
    }
}
