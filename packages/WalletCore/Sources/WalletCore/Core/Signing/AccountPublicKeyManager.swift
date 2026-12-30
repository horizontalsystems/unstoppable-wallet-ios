import CryptoKit
import Foundation
import HdWalletKit
import HsToolKit

/// The public keys and the fingerprint of the accounts that store a secret, so that addresses need no secret read. It holds
/// nothing for watch and passkey accounts. Safe to call from any thread.
///
/// `@unchecked Sendable`: it has no mutable state and the storage is thread-safe; the logger is used as everywhere else in
/// the app.
public final class AccountPublicKeyManager: @unchecked Sendable {
    private static let fingerprintKeyRef = "fingerprint"
    private static let fingerprintKind = "fingerprint"

    private let storage: AccountPublicKeyStorage
    private let publicKeyRequests: @Sendable (Account) -> [PublicKeyRequest]
    private let accountExists: @Sendable (String) -> Bool
    private let isBlocked: @Sendable () -> Bool
    private let logger: Logger

    private let queue = DispatchQueue(label: "\(AppConfig.label).account-public-key-manager", qos: .utility)

    /// `publicKeyRequests`: the keys to hold for an account. `accountExists`: whether an account with the id is stored.
    /// `isBlocked`: whether nothing may be stored now, because the accounts wait to be wiped. Both are asked inside
    /// `AccountStorage.withWrite`, so that keys are never saved for an account that was just deleted or is about to be.
    init(
        storage: AccountPublicKeyStorage,
        logger: Logger,
        publicKeyRequests: @escaping @Sendable (Account) -> [PublicKeyRequest],
        accountExists: @escaping @Sendable (String) -> Bool,
        isBlocked: @escaping @Sendable () -> Bool
    ) {
        self.storage = storage
        self.logger = logger
        self.publicKeyRequests = publicKeyRequests
        self.accountExists = accountExists
        self.isBlocked = isBlocked
    }
}

public extension AccountPublicKeyManager {
    /// 33 bytes compressed for secp256k1, 32 bytes for ed25519; `nil` when it is not stored.
    func publicKey(account: Account, key: KeyRef) -> Data? {
        value(accountId: account.id, request: PublicKeyRequest(key: key, kind: .publicKey))
    }

    /// `nil` when it is not stored, or stored with an invalid value. Its version is the generic `xpub` for a mnemonic account,
    /// and the one of the imported key for an extended key account.
    func extendedPublicKey(account: Account, key: KeyRef) -> HDPublicKey? {
        try? storedExtendedPublicKey(accountId: account.id, key: key)
    }

    /// The bytes of `AccountType.uniqueId()`.
    func fingerprint(account: Account) -> Data? {
        try? storage.value(accountId: account.id, keyRef: Self.fingerprintKeyRef, kind: Self.fingerprintKind)
    }
}

extension AccountPublicKeyManager {
    /// The id a backup of the account carries: the stored fingerprint, else `AccountType.uniqueId()`, for an account without a
    /// secret and until the backfill has stored it.
    func uniqueId(account: Account) -> Data {
        fingerprint(account: account) ?? account.type.uniqueId()
    }

    /// `backfillIfNeeded` on a background queue, after deleting what a failed removal left behind.
    func startBackfill(accounts: [Account]) {
        queue.async { [weak self] in
            self?.deleteOrphans()
            self?.backfillIfNeeded(accounts: accounts)
        }
    }

    /// Derives what is not stored yet; an account that has everything costs one database read. A failure is logged, and the
    /// next call tries again.
    func backfillIfNeeded(accounts: [Account]) {
        for account in accounts {
            guard !isBlocked() else {
                return
            }

            guard let secret = AccountSecret(accountType: account.type) else {
                continue
            }

            do {
                try populate(account: account, secret: secret)
            } catch AccountSignerError.secretUnavailable {
                // the wait for the wipe began during the derivation: expected, so not logged
                return
            } catch {
                log(accountId: account.id, error: error)
            }
        }
    }

    func deleteOrphans() {
        do {
            try AccountStorage.withWrite {
                try storage.deleteOrphans()
            }
        } catch {
            log(error: error)
        }
    }

    /// Stores the keys and the fingerprint that are missing. A key that cannot be derived does not keep the others out; when
    /// the secret itself is not usable, only the fingerprint is stored. Logs once, however many keys failed. Throws
    /// `AccountSignerError.secretUnavailable` only as `save` does.
    func populate(account: Account, secret: borrowing AccountSecret) throws {
        guard account.hasSecret else {
            return
        }

        let stored = try Set(storage.records(accountId: account.id).map { RecordId(keyRef: $0.keyRef, kind: $0.kind) })
        var records = [AccountPublicKeyRecord]()

        if !stored.contains(RecordId(keyRef: Self.fingerprintKeyRef, kind: Self.fingerprintKind)) {
            records.append(AccountPublicKeyRecord(accountId: account.id, keyRef: Self.fingerprintKeyRef, kind: Self.fingerprintKind, value: account.type.uniqueId()))
        }

        let deriver = SoftwareKeyDeriver(secret: secret)
        var failure: Error?

        for request in publicKeyRequests(account) {
            let keyRef = try Self.encoded(request.key)

            guard !stored.contains(RecordId(keyRef: keyRef, kind: request.kind.rawValue)) else {
                continue
            }

            do {
                try records.append(AccountPublicKeyRecord(accountId: account.id, keyRef: keyRef, kind: request.kind.rawValue, value: deriver.publicKey(request)))
            } catch {
                failure = failure ?? error

                if let error = error as? AccountSignerError, [.invalidSecret, .secretUnavailable].contains(error) {
                    break
                }
            }
        }

        if let failure {
            log(accountId: account.id, error: failure)
        }

        try save(records: records, accountId: account.id)
    }

    /// `nil` only when it is not stored: a failed read throws, so that a check against it cannot be skipped by one.
    func storedPublicKey(accountId: String, key: KeyRef) throws -> Data? {
        try storedValue(accountId: accountId, request: PublicKeyRequest(key: key, kind: .publicKey))
    }

    /// `nil` when it is not stored, or when the stored value is not the public key of an HD account. A failed read throws.
    func storedExtendedPublicKey(accountId: String, key: KeyRef) throws -> HDPublicKey? {
        try storedValue(accountId: accountId, request: PublicKeyRequest(key: key, kind: .extendedPublicKey)).flatMap { Self.accountPublicKey(extendedKey: $0, key: key) }
    }

    /// `values` in the order of `requests`. Throws when nothing may be stored now, so that a parked request keeps waiting.
    func store(accountId: String, requests: [PublicKeyRequest], values: [Data]) throws {
        let records = try zip(requests, values).map { request, value in
            try AccountPublicKeyRecord(accountId: accountId, keyRef: Self.encoded(request.key), kind: request.kind.rawValue, value: value)
        }

        try save(records: records, accountId: accountId)
    }

    /// Reads a key that is not stored, or stored with an invalid value, from the signer of the account and stores it. Returns
    /// whether the value read is stored now. A failure is logged, also when the signer returns anything but one valid key.
    func load(request: PublicKeyRequest, signer: any IAccountSigner, context: SigningContext, initiation: SecretInitiation) async -> Bool {
        do {
            let values = try await signer.publicKeys(for: [request], context: context, initiation: initiation)
            guard values.count == 1, Self.isValid(value: values[0], request: request) else {
                throw AccountSigningKeys.KeyError.invalidPublicKey
            }
            try store(accountId: context.accountId, requests: [request], values: values)
            // nothing is saved for an account that was deleted meanwhile
            return try storedValue(accountId: context.accountId, request: request) == values[0]
        } catch {
            log(accountId: context.accountId, error: error)
            return false
        }
    }

    /// Called inside the `AccountStorage.withWrite` that deletes the account.
    func remove(accountId: String) {
        do {
            try storage.delete(accountId: accountId)
        } catch {
            log(accountId: accountId, error: error)
        }
    }

    /// Called inside the `AccountStorage.withWrite` that deletes the accounts.
    func clear() {
        do {
            try storage.clear()
        } catch {
            log(error: error)
        }
    }
}

private extension AccountPublicKeyManager {
    struct RecordId: Hashable {
        let keyRef: String
        let kind: String
    }

    static func encoded(_ key: KeyRef) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try String(decoding: encoder.encode(key), as: UTF8.self)
    }

    static func isValid(value: Data, request: PublicKeyRequest) -> Bool {
        switch request.kind {
        case .publicKey: return request.key.isValid(publicKey: value)
        case .extendedPublicKey: return accountPublicKey(extendedKey: value, key: request.key) != nil
        }
    }

    /// `nil` unless `extendedKey` is the serialized public key of an HD account (depth 3): the only level the chains derive
    /// their addresses from.
    static func accountPublicKey(extendedKey: Data, key: KeyRef) -> HDPublicKey? {
        guard let extendedKey = try? HDExtendedKey(data: extendedKey), extendedKey.derivedType == .account, case let .public(publicKey) = extendedKey,
              key.isValid(publicKey: Data(publicKey.raw))
        else {
            return nil
        }

        return publicKey
    }

    func value(accountId: String, request: PublicKeyRequest) -> Data? {
        try? storedValue(accountId: accountId, request: request)
    }

    func storedValue(accountId: String, request: PublicKeyRequest) throws -> Data? {
        try storage.value(accountId: accountId, keyRef: Self.encoded(request.key), kind: request.kind.rawValue)
    }

    /// Throws `AccountSignerError.secretUnavailable` while the accounts wait to be wiped. For an account that is no longer
    /// stored it does nothing: there is nothing to try again.
    func save(records: [AccountPublicKeyRecord], accountId: String) throws {
        guard !records.isEmpty else {
            return
        }

        try AccountStorage.withWrite {
            guard !isBlocked() else {
                throw AccountSignerError.secretUnavailable
            }
            guard accountExists(accountId) else {
                return
            }
            try storage.save(records: records)
        }
    }

    /// The log is persistent and the account id is the password of the Monero and Zano wallet files, so only a one-way tag of
    /// it is logged, and of a foreign error only its type and code: a database error carries the arguments of its statement.
    func log(accountId: String? = nil, error: Error) {
        let tag = accountId.map { SHA256.hash(data: Data($0.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined() } ?? "-"
        let description = (error as? AccountSignerError).map { String(reflecting: $0) } ?? "\(type(of: error)) \((error as NSError).code)"

        logger.log(level: .error, message: "Public keys failed for account tag \(tag): \(description)", context: ["Signing"], save: true)
    }
}
