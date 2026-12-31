import Foundation
import GRDB
import HdWalletKit
import HsToolKit
import MarketKit
@testable import WalletBitcoin
@testable import WalletCore

/// Hands out a fixed secret, as the keychain does for the account it belongs to, and counts the reads.
final class InMemorySecretSource: ISecretSource, @unchecked Sendable {
    private let secret: AccountSecret
    private let lock = NSLock()
    private var _readCount = 0

    let requiresUserInteraction = false

    init(secret: AccountSecret) {
        self.secret = secret
    }

    var readCount: Int {
        lock.withLock { _readCount }
    }

    func withSecret<T: Sendable>(
        accountId _: String,
        purpose _: SecretPurpose,
        initiation _: SecretInitiation,
        _ body: (borrowing AccountSecret) throws -> T
    ) async throws -> T {
        lock.withLock { _readCount += 1 }
        return try body(secret)
    }
}

/// An account with the signing parts of `Core` around it. The public keys of its first ten HD accounts are stored, as after
/// the backfill.
struct BitcoinSigningEnvironment {
    let account: Account
    let secretSource: InMemorySecretSource
    let publicKeyManager: AccountPublicKeyManager
    let storage: AccountPublicKeyStorage
    private let signerProvider: SignerProvider
    private let signingKeys: AccountSigningKeys

    init(accountType: AccountType) throws {
        account = Account(id: UUID().uuidString, level: 0, name: "Test", type: accountType, origin: .restored, backedUp: true, fileBackedUp: false)

        storage = try AccountPublicKeyStorage(database: DatabaseQueue())
        publicKeyManager = AccountPublicKeyManager(
            storage: storage,
            logger: Logger(minLogLevel: .error),
            publicKeyRequests: { CoreKeyRefs.publicKeyRequests(accountType: $0.type, blockchainTypes: BtcBlockchainManager.blockchainTypes) },
            accountExists: { _ in true },
            isBlocked: { false }
        )
        publicKeyManager.backfillIfNeeded(accounts: [account])

        secretSource = InMemorySecretSource(secret: AccountSecret(accountType: accountType) ?? .evmPrivateKey(data: Data()))
        let reader = SecretReader(source: secretSource, pendingRequestStore: PendingSecretRequestStore(), isBlocked: { false })
        signerProvider = SignerProvider(secretReader: reader, publicKeyManager: publicKeyManager)
        signingKeys = AccountSigningKeys(signerProvider: signerProvider, publicKeyManager: publicKeyManager)
    }

    var kitKeysProvider: BitcoinKitKeysProvider {
        BitcoinKitKeysProvider(
            signer: { [signerProvider] in signerProvider.signer(for: $0) },
            extendedPublicKey: { [signingKeys] in try signingKeys.extendedPublicKey(account: $0, key: $1, blockchainUid: $2.uid, onStored: {}) },
            storedExtendedPublicKey: { [publicKeyManager] in publicKeyManager.extendedPublicKey(account: $0, key: $1) },
            loadExtendedPublicKey: { [signingKeys] in await signingKeys.loadExtendedPublicKey(account: $0, key: $1, blockchainUid: $2.uid) }
        )
    }

    func kitKeys(purpose: Purpose, coinType: UInt32 = 0, blockchainType: BlockchainType = .bitcoin) throws -> BitcoinKitKeys {
        try kitKeysProvider.keys(account: account, purpose: purpose, coinType: coinType, blockchainType: blockchainType)
    }

    func inputSigner(purpose: Purpose, coinType: UInt32 = 0) throws -> BitcoinInputSignerAdapter {
        switch try kitKeys(purpose: purpose, coinType: coinType) {
        case let .source(_, inputSigner), let .accountKey(_, inputSigner): return inputSigner
        case .watchKey, .watchAddress: throw AdapterError.unsupportedAccount
        }
    }

    func loadExtendedPublicKey(key: KeyRef) async -> HDPublicKey? {
        await signingKeys.loadExtendedPublicKey(account: account, key: key, blockchainUid: BlockchainType.bitcoin.uid)
    }

    func replaceStoredExtendedPublicKey(key: KeyRef, with publicKey: HDPublicKey) throws {
        let request = PublicKeyRequest(key: key, kind: .extendedPublicKey)
        try publicKeyManager.store(accountId: account.id, requests: [request], values: [HDExtendedKey.public(key: publicKey).serialized])
    }
}

/// The accounts of the test mnemonic, and what BitcoinCore derives from its seed.
enum BitcoinSigningFixture {
    static let mnemonic = AccountType.mnemonic(words: Array(repeating: "abandon", count: 11) + ["about"], salt: "", bip39Compliant: true)

    static func wallet(purpose: Purpose, coinType: UInt32 = 0) throws -> HDWallet {
        guard let seed = mnemonic.mnemonicSeed else {
            throw AdapterError.unsupportedAccount
        }

        let version: HDExtendedKeyVersion
        switch purpose {
        case .bip44, .bip86: version = .xprv
        // CoreKeyRefs opens no purposes for Litecoin with a key whose version does not list Litecoin, and yprv lists only Bitcoin
        case .bip49: version = coinType == LitecoinAdapter.coinType ? .Mtpv : .yprv
        case .bip84: version = .zprv
        }

        return HDWallet(seed: seed, coinType: coinType, xPrivKey: version.rawValue, purpose: purpose)
    }

    static func masterKeyAccount(purpose: Purpose, coinType: UInt32 = 0) throws -> AccountType {
        try .hdExtendedKey(key: .private(key: wallet(purpose: purpose, coinType: coinType).masterKey))
    }

    static func accountKeyAccount(purpose: Purpose, coinType: UInt32 = 0, account: Int) throws -> AccountType {
        try .hdExtendedKey(key: .private(key: wallet(purpose: purpose, coinType: coinType).privateKey(account: account)))
    }
}
