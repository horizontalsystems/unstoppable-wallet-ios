import HdWalletKit
import WalletCore

/// The key references of one account for one purpose and coin type. It holds paths only, no secret.
struct BitcoinAccountKeys: Sendable, Equatable {
    enum Mode: Sendable, Equatable {
        /// A mnemonic or a master private key: any number of HD accounts.
        case hdAccounts
        /// An account-level private key: its kit knows one account and reports it as 0, whatever its real index is.
        case singleAccount
    }

    private let firstAccountKey: KeyRef

    var mode: Mode {
        firstAccountKey.source == .accountKey ? .singleAccount : .hdAccounts
    }

    /// `nil` for an account that signs nothing with this purpose and coin type.
    static func make(accountType: AccountType, purpose: Purpose, coinType: UInt32) -> BitcoinAccountKeys? {
        CoreKeyRefs.bitcoinAccountKey(accountType: accountType, purpose: purpose, coinType: coinType, account: 0).map { BitcoinAccountKeys(firstAccountKey: $0) }
    }

    func accountKey(account: UInt32) -> KeyRef {
        let index = KeyRef.hardened(account)

        switch firstAccountKey.source {
        case let .derived(path, seed): return .derived(curve: firstAccountKey.curve, path: path.dropLast() + [index], seed: seed)
        case let .extendedKeyChild(path): return KeyRef(curve: firstAccountKey.curve, source: .extendedKeyChild(path: path.dropLast() + [index]))
        case .accountKey: return firstAccountKey
        }
    }

    func childKey(account: Int, external: Bool, index: Int) -> KeyRef {
        CoreKeyRefs.bitcoinChildKey(accountKey: accountKey(account: UInt32(account)), external: external, index: UInt32(index))
    }
}
