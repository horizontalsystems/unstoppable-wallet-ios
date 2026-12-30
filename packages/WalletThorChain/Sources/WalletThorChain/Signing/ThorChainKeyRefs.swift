import WalletCore

/// The key an account signs with on THORChain and Maya: one for both networks, whose addresses differ only by the prefix.
enum ThorChainKeyRefs {
    /// m/44'/931'/0'/0/0 (BIP32), the path of `ThorChainKit.Signer`, from the seed that honours the account's `bip39Compliant` flag.
    static let account = KeyRef.derived(curve: .secp256k1, path: [KeyRef.hardened(44), KeyRef.hardened(931), KeyRef.hardened(0), 0, 0])

    /// `nil` for an account that cannot sign on THORChain and Maya. A phrase with no words is one: its seed, and so its key,
    /// is known to everyone.
    static func key(accountType: AccountType) -> KeyRef? {
        switch accountType {
        case let .mnemonic(words, _, _): return words.isEmpty ? nil : account
        default: return nil
        }
    }
}
