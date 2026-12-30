import Foundation
import GRDB
import HsToolKit
@testable import WalletCore
@testable import WalletThorChain

/// Hands out fixed secrets by account id, as the keychain does.
private final class InMemorySecretSource: ISecretSource {
    private let secrets: [String: AccountSecret]

    let requiresUserInteraction = false

    init(secrets: [String: AccountSecret]) {
        self.secrets = secrets
    }

    func withSecret<T: Sendable>(
        accountId: String,
        purpose _: SecretPurpose,
        initiation _: SecretInitiation,
        _ body: (borrowing AccountSecret) throws -> T
    ) async throws -> T {
        guard let secret = secrets[accountId] else {
            throw AccountSignerError.secretUnavailable
        }

        return try body(secret)
    }
}

/// Accounts with the signing parts of `Core` around them. Their public keys are stored, as after the backfill, unless
/// `isBackfilled` is false.
struct ThorChainSigningEnvironment {
    private let publicKeyManager: AccountPublicKeyManager
    private let signingKeys: AccountSigningKeys

    init(accounts: [Account], isBackfilled: Bool = true) throws {
        let plugin = ThorChainPlugin()
        publicKeyManager = try AccountPublicKeyManager(
            storage: AccountPublicKeyStorage(database: DatabaseQueue()),
            logger: Logger(minLogLevel: .error),
            publicKeyRequests: { plugin.publicKeyRequests(account: $0) },
            accountExists: { _ in true },
            isBlocked: { false }
        )
        if isBackfilled {
            publicKeyManager.backfillIfNeeded(accounts: accounts)
        }

        var secrets = [String: AccountSecret]()
        for account in accounts {
            secrets[account.id] = AccountSecret(accountType: account.type)
        }

        let reader = SecretReader(source: InMemorySecretSource(secrets: secrets), pendingRequestStore: PendingSecretRequestStore(), isBlocked: { false })
        let signerProvider = SignerProvider(secretReader: reader, publicKeyManager: publicKeyManager)
        signingKeys = AccountSigningKeys(signerProvider: signerProvider, publicKeyManager: publicKeyManager)
    }

    /// What the plugin takes from `PluginContext`.
    var signingKeyProvider: (Account, KeyRef) throws -> SigningKey {
        { try signingKey(account: $0, key: $1) }
    }

    func signingKey(account: Account, key: KeyRef = ThorChainKeyRefs.account, onStored: @escaping @Sendable () -> Void = {}) throws -> SigningKey {
        try signingKeys.signingKey(account: account, key: key, blockchainUid: "thorchain", onStored: onStored)
    }

    func adapter(account: Account) throws -> ThorChainSignerAdapter {
        try ThorChainSignerAdapter(signingKey: signingKey(account: account), purpose: .transaction)
    }

    func replaceStoredPublicKey(account: Account, with publicKey: Data) throws {
        try publicKeyManager.store(accountId: account.id, requests: [PublicKeyRequest(key: ThorChainKeyRefs.account, kind: .publicKey)], values: [publicKey])
    }
}
