import Foundation
import GRDB
import HsToolKit
import MarketKit
@testable import WalletCore

/// Hands out a fixed secret and counts the reads.
final class InMemorySecretSource: ISecretSource, @unchecked Sendable {
    private let secret: AccountSecret
    private let lock = NSLock()
    private var _readCount = 0
    private let onRead: @Sendable () -> Void

    let requiresUserInteraction: Bool

    /// `onRead` runs before the secret is handed out, as the prompt of an interactive source does.
    init(secret: AccountSecret, requiresUserInteraction: Bool = false, onRead: @escaping @Sendable () -> Void = {}) {
        self.secret = secret
        self.requiresUserInteraction = requiresUserInteraction
        self.onRead = onRead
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
        onRead()
        return try body(secret)
    }
}

enum SigningFixture {
    static let words = Array(repeating: "abandon", count: 11) + ["about"]
    /// Composed characters: the standard and the non-standard seed of these words differ.
    static let accentedWords = Array(repeating: "\u{E1}baco", count: 12)

    static let blockchainTypes: [BlockchainType] = [.ethereum, .tron, .bitcoin, .bitcoinCash, .ecash, .litecoin, .dash]

    static func account(id: String = UUID().uuidString, type: AccountType) -> Account {
        Account(id: id, level: 0, name: "Test", type: type, origin: .restored, backedUp: true, fileBackedUp: false)
    }

    /// The default database is in memory.
    static func publicKeyManager(
        database: DatabaseQueue? = nil,
        requests: @escaping @Sendable (Account) -> [PublicKeyRequest] = { CoreKeyRefs.publicKeyRequests(accountType: $0.type, blockchainTypes: SigningFixture.blockchainTypes) },
        accountExists: @escaping @Sendable (String) -> Bool = { _ in true },
        isBlocked: @escaping @Sendable () -> Bool = { false }
    ) throws -> (AccountPublicKeyManager, AccountPublicKeyStorage) {
        let storage = try AccountPublicKeyStorage(database: database ?? DatabaseQueue())
        let manager = AccountPublicKeyManager(storage: storage, logger: Logger(minLogLevel: .error), publicKeyRequests: requests, accountExists: accountExists, isBlocked: isBlocked)

        return (manager, storage)
    }
}
