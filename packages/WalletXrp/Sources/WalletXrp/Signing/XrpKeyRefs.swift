import WalletCore

/// The key an account signs with on the XRP Ledger.
enum XrpKeyRefs {
    /// m/44'/144'/0'/0/0, the path of `XrpKit.Signer`, from the seed that honours the account's `bip39Compliant` flag.
    static let account = KeyRef.derived(curve: .secp256k1, path: [KeyRef.hardened(44), KeyRef.hardened(144), KeyRef.hardened(0), 0, 0])

    /// `nil` for an account that cannot sign on the XRP Ledger.
    static func key(accountType: AccountType) -> KeyRef? {
        switch accountType {
        case .mnemonic: return account
        default: return nil
        }
    }
}
