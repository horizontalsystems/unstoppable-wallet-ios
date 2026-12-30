import BitcoinCore
import HdWalletKit
@preconcurrency import MarketKit
import WalletCore

/// What a kit of the Bitcoin family is created from. A mnemonic or a master private key must use `source`, and only an
/// account-level private key `accountKey`: a kit database holds the keys of all its accounts, and a kit of a single account
/// would take them for its own.
enum BitcoinKitKeys {
    /// A mnemonic or a master private key.
    case source(BitcoinPublicKeySource, BitcoinInputSignerAdapter)
    /// An account-level private key: the public key of that account.
    case accountKey(HDPublicKey, BitcoinInputSignerAdapter)
    /// A watched extended public key.
    case watchKey(HDExtendedKey)
    /// A watched address, with the token type of the account: the kit follows it, not the token of the wallet.
    case watchAddress(String, TokenType)
}

/// The one place that decides which keys the kit of an account is created from.
struct BitcoinKitKeysProvider {
    let signer: (Account) -> (any IAccountSigner)?
    /// Throws when the key is not stored, after starting to read it.
    let extendedPublicKey: (Account, KeyRef, BlockchainType) throws -> HDPublicKey
    let storedExtendedPublicKey: @Sendable (Account, KeyRef) -> HDPublicKey?
    let loadExtendedPublicKey: @Sendable (Account, KeyRef, BlockchainType) async -> HDPublicKey?

    /// Throws `AdapterError.unsupportedAccount` for an account that has no kit, and an error of `extendedPublicKey` while the
    /// key of the first account is missing.
    func keys(account: Account, purpose: Purpose, coinType: UInt32, blockchainType: BlockchainType) throws -> BitcoinKitKeys {
        switch account.type {
        case let .hdExtendedKey(key: .public(publicKey)):
            return .watchKey(.public(key: publicKey))
        case let .btcAddress(address, _, tokenType):
            return .watchAddress(address, tokenType)
        default:
            guard let keys = BitcoinAccountKeys.make(accountType: account.type, purpose: purpose, coinType: coinType), let signer = signer(account) else {
                throw AdapterError.unsupportedAccount
            }

            let publicKey = try extendedPublicKey(account, keys.accountKey(account: 0), blockchainType)
            let inputSigner = BitcoinInputSignerAdapter(signer: signer, keys: keys, accountId: account.id, blockchainUid: blockchainType.uid)

            switch keys.mode {
            case .singleAccount:
                return .accountKey(publicKey, inputSigner)
            case .hdAccounts:
                // the look-ups read only the `id` and the `type` of the account, which never change
                let account = UncheckedSendable(value: account)
                let source = BitcoinPublicKeySource(
                    keys: keys,
                    stored: { [storedExtendedPublicKey] in storedExtendedPublicKey(account.value, $0) },
                    load: { [loadExtendedPublicKey] in await loadExtendedPublicKey(account.value, $0, blockchainType) }
                )
                return .source(source, inputSigner)
            }
        }
    }
}

extension BitcoinKitKeysProvider {
    init(context: PluginContext) {
        let accountPublicKeys = context.accountPublicKeys
        // `loadExtendedPublicKey(account:key:blockchainType:)` may be called from any thread
        let sendableContext = UncheckedSendable(value: context)

        self.init(
            signer: { context.signerProvider.signer(for: $0) },
            extendedPublicKey: { try context.extendedPublicKey(account: $0, key: $1, blockchainType: $2) },
            storedExtendedPublicKey: { accountPublicKeys.extendedPublicKey(account: $0, key: $1) },
            loadExtendedPublicKey: { await sendableContext.value.loadExtendedPublicKey(account: $0, key: $1, blockchainType: $2) }
        )
    }
}

/// Carries an object of a type that is not `Sendable` into a `@Sendable` closure. Each use says why that is safe.
private struct UncheckedSendable<Value>: @unchecked Sendable {
    let value: Value
}
