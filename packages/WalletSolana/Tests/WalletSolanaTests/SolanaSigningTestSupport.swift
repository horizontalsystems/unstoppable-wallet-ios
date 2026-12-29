import Foundation
import GRDB
import HsToolKit
@testable import WalletCore
@testable import WalletSolana

/// Hands out a fixed secret, as the keychain does for the account it belongs to.
final class InMemorySecretSource: ISecretSource {
    private let secret: AccountSecret

    let requiresUserInteraction = false

    init(secret: AccountSecret) {
        self.secret = secret
    }

    func withSecret<T: Sendable>(
        accountId _: String,
        purpose _: SecretPurpose,
        initiation _: SecretInitiation,
        _ body: (borrowing AccountSecret) throws -> T
    ) async throws -> T {
        try body(secret)
    }
}

/// An account with the signing parts of `Core` around it. Its Solana public key is stored, as after the backfill, unless
/// `isBackfilled` is false.
struct SolanaSigningEnvironment {
    let account: Account
    let signerProvider: SignerProvider
    private let publicKeyManager: AccountPublicKeyManager
    private let signingKeys: AccountSigningKeys

    init(accountType: AccountType, isBackfilled: Bool = true) throws {
        account = Account(id: UUID().uuidString, level: 0, name: "Test", type: accountType, origin: .restored, backedUp: true, fileBackedUp: false)

        let plugin = SolanaPlugin(alchemyApiKeys: [], jupiterApiKey: nil)
        publicKeyManager = try AccountPublicKeyManager(
            storage: AccountPublicKeyStorage(database: DatabaseQueue()),
            logger: Logger(minLogLevel: .error),
            publicKeyRequests: { plugin.publicKeyRequests(account: $0) },
            accountExists: { _ in true },
            isBlocked: { false }
        )
        if isBackfilled {
            publicKeyManager.backfillIfNeeded(accounts: [account])
        }

        let secret = AccountSecret(accountType: accountType) ?? .evmPrivateKey(data: Data())
        let reader = SecretReader(source: InMemorySecretSource(secret: secret), pendingRequestStore: PendingSecretRequestStore(), isBlocked: { false })
        signerProvider = SignerProvider(secretReader: reader, publicKeyManager: publicKeyManager)
        signingKeys = AccountSigningKeys(signerProvider: signerProvider, publicKeyManager: publicKeyManager)
    }

    func signingKey(onStored: @escaping @Sendable () -> Void = {}) throws -> SigningKey {
        try signingKeys.signingKey(account: account, key: SolanaKeyRefs.account, blockchainUid: "solana", onStored: onStored)
    }

    func adapter(purpose: SigningContext.Purpose = .transaction) throws -> SolanaSignerAdapter {
        try SolanaSignerAdapter(signingKey: signingKey(), purpose: purpose)
    }

    func replaceStoredPublicKey(with publicKey: Data) throws {
        try publicKeyManager.store(accountId: account.id, requests: [PublicKeyRequest(key: SolanaKeyRefs.account, kind: .publicKey)], values: [publicKey])
    }
}
