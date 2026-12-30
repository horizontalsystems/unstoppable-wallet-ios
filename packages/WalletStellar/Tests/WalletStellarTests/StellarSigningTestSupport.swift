import Foundation
import GRDB
import HsToolKit
import Testing
@testable import WalletCore
@testable import WalletStellar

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

/// An account with the signing parts of `Core` around it. Its Stellar public key is stored, as after the backfill.
struct StellarSigningEnvironment {
    private let account: Account
    private let key: KeyRef
    private let publicKeyManager: AccountPublicKeyManager
    private let signingKeys: AccountSigningKeys

    init(accountType: AccountType) throws {
        key = try #require(StellarKeyRefs.key(accountType: accountType))
        account = Account(id: UUID().uuidString, level: 0, name: "Test", type: accountType, origin: .restored, backedUp: true, fileBackedUp: false)

        let plugin = StellarPlugin()
        publicKeyManager = try AccountPublicKeyManager(
            storage: AccountPublicKeyStorage(database: DatabaseQueue()),
            logger: Logger(minLogLevel: .error),
            publicKeyRequests: { plugin.publicKeyRequests(account: $0) },
            accountExists: { _ in true },
            isBlocked: { false }
        )
        publicKeyManager.backfillIfNeeded(accounts: [account])

        let secret = try #require(AccountSecret(accountType: accountType))
        let reader = SecretReader(source: InMemorySecretSource(secret: secret), pendingRequestStore: PendingSecretRequestStore(), isBlocked: { false })
        signingKeys = AccountSigningKeys(signerProvider: SignerProvider(secretReader: reader, publicKeyManager: publicKeyManager), publicKeyManager: publicKeyManager)
    }

    func adapter(purpose: SigningContext.Purpose = .transaction) throws -> StellarSignerAdapter {
        try StellarSignerAdapter(signingKey: signingKeys.signingKey(account: account, key: key, blockchainUid: "stellar", onStored: {}), purpose: purpose)
    }

    func replaceStoredPublicKey(with publicKey: Data) throws {
        try publicKeyManager.store(accountId: account.id, requests: [PublicKeyRequest(key: key, kind: .publicKey)], values: [publicKey])
    }
}
