import CryptoKit
import EvmKit
import Foundation
import HdWalletKit
import MarketKit
import TronKit

public class AccountStorage {
    /// Managers and direct storage clients can share the same keychain service.
    /// The cache takes this lock first, then calls the same guarded storage APIs.
    /// Publishers must only be notified after the outer write has returned.
    private static let writeLock = NSRecursiveLock()

    static func withWrite<T>(_ body: () throws -> T) rethrows -> T {
        try writeLock.withLock(body)
    }

    private let keychainStorage: KeychainStorage
    private let storage: AccountRecordStorage
    /// Only locally created keys are eligible. No deletion requests are read from disk.
    private var pendingRemovals = [String: SHA256.Digest]()

    public init(keychainStorage: KeychainStorage, storage: AccountRecordStorage) {
        self.keychainStorage = keychainStorage
        self.storage = storage
    }

    /// `nil` when a secret is absent or malformed, or its read failed for good (`KeychainReadError.failed`).
    /// Throws `KeychainReadError.unavailable` when the keychain cannot be read yet (device locked)
    private func createAccount(record: AccountRecord) throws -> Account? {
        guard let typeName = TypeName(rawValue: record.type), let origin = AccountOrigin(rawValue: record.origin) else {
            return nil
        }

        let id = record.id
        let type: AccountType

        switch typeName {
        case .mnemonic:
            guard let words = try recoverStringArray(id: id, typeName: typeName, keyName: .words), let salt: String = try recover(id: id, typeName: typeName, keyName: .salt) else {
                return nil
            }

            let compliant = record.bip39Compliant ?? Self.bip39Compliant(words: words, salt: salt)

            type = .mnemonic(words: words, salt: salt, bip39Compliant: compliant)
        case .passkeyOwned:
            guard let credentialID = try recoverData(id: id, typeName: typeName, keyName: .credentialID) else {
                return nil
            }

            type = .passkeyOwned(credentialID: credentialID)
        case .evmPrivateKey:
            guard let data = try recoverData(id: id, typeName: typeName, keyName: .data) else {
                return nil
            }

            type = .evmPrivateKey(data: data)
        case .trcPrivateKey:
            guard let data = try recoverData(id: id, typeName: typeName, keyName: .data) else {
                return nil
            }

            type = .trcPrivateKey(data: data)
        case .stellarSecretKey:
            guard let secretSeed: String = try recover(id: id, typeName: typeName, keyName: .data) else {
                return nil
            }

            type = .stellarSecretKey(secretSeed: secretSeed)
        case .evmAddress:
            guard let data = try recoverData(id: id, typeName: typeName, keyName: .data) else {
                return nil
            }

            type = .evmAddress(address: EvmKit.Address(raw: data))
        case .tronAddress:
            guard let data = try recoverData(id: id, typeName: typeName, keyName: .data) else {
                return nil
            }

            type = try .tronAddress(address: TronKit.Address(raw: data))
        case .tonAddress:
            guard let address = record.dataKey else {
                return nil
            }

            type = .tonAddress(address: address)
        case .solanaAddress:
            guard let address = record.dataKey else {
                return nil
            }

            type = .solanaAddress(address: address)
        case .stellarAccount:
            guard let accountId = record.dataKey else {
                return nil
            }

            type = .stellarAccount(accountId: accountId)
        case .xrpAddress:
            guard let address = record.dataKey else {
                return nil
            }

            type = .xrpAddress(address: address)
        case .nearAddress:
            guard let address = record.dataKey else {
                return nil
            }

            type = .nearAddress(address: address)
        case .thorChainAddress:
            guard let address = record.dataKey else {
                return nil
            }

            type = .thorChainAddress(address: address)
        case .mayaChainAddress:
            guard let address = record.dataKey else {
                return nil
            }

            type = .mayaChainAddress(address: address)
        case .hdExtendedKey:
            guard let data = try recoverData(id: id, typeName: typeName, keyName: .data), let key = try? HDExtendedKey.deserialize(data: data) else {
                return nil
            }

            type = .hdExtendedKey(key: key)
        case .btcAddress:
            guard let address = record.wordsKey,
                  let tokenTypeId = record.dataKey,
                  let tokenType = TokenType(id: tokenTypeId),
                  let blockchainTypeUid = record.saltKey
            else {
                return nil
            }

            type = .btcAddress(address: address, blockchainType: BlockchainType(uid: blockchainTypeUid), tokenType: tokenType)
        case .moneroWatchAccount:
            let viewKey: String? = try recover(id: id, typeName: typeName, keyName: .data)
            guard let address = record.wordsKey, let viewKey else {
                return nil
            }

            type = .moneroWatchAccount(address: address, viewKey: viewKey)
        case .zcashViewingKey:
            guard let ufvk: String = try recover(id: id, typeName: typeName, keyName: .data) else {
                return nil
            }

            type = .zcashViewingKey(ufvk: ufvk)
        case .moneroMnemonic:
            guard let words = try recoverStringArray(id: id, typeName: typeName, keyName: .words), let passphrase: String = try recover(id: id, typeName: typeName, keyName: .salt) else {
                return nil
            }

            type = .moneroMnemonic(words: words, passphrase: passphrase)
        }

        return Account(
            id: id,
            level: record.level,
            name: record.name,
            type: type,
            origin: origin,
            backedUp: record.backedUp,
            fileBackedUp: record.fileBackedUp
        )
    }

    private func createRecord(account: Account, createdKeys: inout [String: SHA256.Digest]) throws -> AccountRecord {
        let id = account.id

        let typeName: TypeName
        var wordsKey: String?
        var saltKey: String?
        var dataKey: String?
        var bip39Compliant: Bool?

        switch account.type {
        case let .mnemonic(words, salt, compliant):
            typeName = .mnemonic
            wordsKey = try store(stringArray: words, id: id, typeName: typeName, keyName: .words, createdKeys: &createdKeys)
            saltKey = try store(salt, id: id, typeName: typeName, keyName: .salt, createdKeys: &createdKeys)
            bip39Compliant = compliant
        case let .passkeyOwned(credentialID):
            typeName = .passkeyOwned
            dataKey = try store(data: credentialID, id: id, typeName: typeName, keyName: .credentialID, createdKeys: &createdKeys)
        case let .evmPrivateKey(data):
            typeName = .evmPrivateKey
            dataKey = try store(data: data, id: id, typeName: typeName, keyName: .data, createdKeys: &createdKeys)
        case let .trcPrivateKey(data):
            typeName = .trcPrivateKey
            dataKey = try store(data: data, id: id, typeName: typeName, keyName: .data, createdKeys: &createdKeys)
        case let .stellarSecretKey(secretSeed):
            typeName = .stellarSecretKey
            dataKey = try store(secretSeed, id: id, typeName: typeName, keyName: .data, createdKeys: &createdKeys)
        case let .evmAddress(address):
            typeName = .evmAddress
            dataKey = try store(data: address.raw, id: id, typeName: typeName, keyName: .data, createdKeys: &createdKeys)
        case let .tronAddress(address):
            typeName = .tronAddress
            dataKey = try store(data: address.raw, id: id, typeName: typeName, keyName: .data, createdKeys: &createdKeys)
        case let .tonAddress(address):
            typeName = .tonAddress
            dataKey = address
        case let .solanaAddress(address):
            typeName = .solanaAddress
            dataKey = address
        case let .stellarAccount(accountId):
            typeName = .stellarAccount
            dataKey = accountId
        case let .xrpAddress(address):
            typeName = .xrpAddress
            dataKey = address
        case let .nearAddress(address):
            typeName = .nearAddress
            dataKey = address
        case let .thorChainAddress(address):
            typeName = .thorChainAddress
            dataKey = address
        case let .mayaChainAddress(address):
            typeName = .mayaChainAddress
            dataKey = address
        case let .hdExtendedKey(key):
            typeName = .hdExtendedKey
            dataKey = try store(data: key.serialized, id: id, typeName: typeName, keyName: .data, createdKeys: &createdKeys)
        case let .btcAddress(address, blockchainType, tokenType):
            typeName = .btcAddress
            wordsKey = address
            saltKey = blockchainType.uid
            dataKey = tokenType.id
        case let .moneroWatchAccount(address, viewKey):
            typeName = .moneroWatchAccount
            wordsKey = address
            dataKey = try store(viewKey, id: id, typeName: typeName, keyName: .data, createdKeys: &createdKeys)
        case let .zcashViewingKey(ufvk):
            typeName = .zcashViewingKey
            dataKey = try store(ufvk, id: id, typeName: typeName, keyName: .data, createdKeys: &createdKeys)
        case let .moneroMnemonic(words, passphrase):
            typeName = .moneroMnemonic
            wordsKey = try store(stringArray: words, id: id, typeName: typeName, keyName: .words, createdKeys: &createdKeys)
            saltKey = try store(passphrase, id: id, typeName: typeName, keyName: .salt, createdKeys: &createdKeys)
        }

        return AccountRecord(
            id: id,
            level: account.level,
            name: account.name,
            type: typeName.rawValue,
            origin: account.origin.rawValue,
            backedUp: account.backedUp,
            fileBackedUp: account.fileBackedUp,
            wordsKey: wordsKey,
            saltKey: saltKey,
            dataKey: dataKey,
            bip39Compliant: bip39Compliant
        )
    }

    private func clearSecureStorage(account: Account) throws {
        let id = account.id

        switch account.type {
        case .mnemonic:
            try keychainStorage.removeValue(for: secureKey(id: id, typeName: .mnemonic, keyName: .words))
            try keychainStorage.removeValue(for: secureKey(id: id, typeName: .mnemonic, keyName: .salt))
        case .passkeyOwned:
            try keychainStorage.removeValue(for: secureKey(id: id, typeName: .passkeyOwned, keyName: .credentialID))
        case .evmPrivateKey:
            try keychainStorage.removeValue(for: secureKey(id: id, typeName: .evmPrivateKey, keyName: .data))
        case .trcPrivateKey:
            try keychainStorage.removeValue(for: secureKey(id: id, typeName: .trcPrivateKey, keyName: .data))
        case .stellarSecretKey:
            try keychainStorage.removeValue(for: secureKey(id: id, typeName: .stellarSecretKey, keyName: .data))
        case .evmAddress:
            try keychainStorage.removeValue(for: secureKey(id: id, typeName: .evmAddress, keyName: .data))
        case .tronAddress:
            try keychainStorage.removeValue(for: secureKey(id: id, typeName: .tronAddress, keyName: .data))
        case .hdExtendedKey:
            try keychainStorage.removeValue(for: secureKey(id: id, typeName: .hdExtendedKey, keyName: .data))
        case .btcAddress:
            try keychainStorage.removeValue(for: secureKey(id: id, typeName: .btcAddress, keyName: .data))
        case .moneroWatchAccount:
            try keychainStorage.removeValue(for: secureKey(id: id, typeName: .moneroWatchAccount, keyName: .data))
        case .zcashViewingKey:
            try keychainStorage.removeValue(for: secureKey(id: id, typeName: .zcashViewingKey, keyName: .data))
        case .moneroMnemonic:
            try keychainStorage.removeValue(for: secureKey(id: id, typeName: .moneroMnemonic, keyName: .words))
            try keychainStorage.removeValue(for: secureKey(id: id, typeName: .moneroMnemonic, keyName: .salt))
        default:
            ()
        }
    }

    private func secureKey(id: String, typeName: TypeName, keyName: KeyName) -> String {
        Self.secureKey(id: id, typeName: typeName, keyName: keyName)
    }

    private func store(stringArray: [String], id: String, typeName: TypeName, keyName: KeyName, createdKeys: inout [String: SHA256.Digest]) throws -> String {
        try store(stringArray.joined(separator: ","), id: id, typeName: typeName, keyName: keyName, createdKeys: &createdKeys)
    }

    private func store(_ value: String, id: String, typeName: TypeName, keyName: KeyName, createdKeys: inout [String: SHA256.Digest]) throws -> String {
        try store(data: Data(value.utf8), id: id, typeName: typeName, keyName: keyName, createdKeys: &createdKeys)
    }

    private func store(data: Data, id: String, typeName: TypeName, keyName: KeyName, createdKeys: inout [String: SHA256.Digest]) throws -> String {
        let key = secureKey(id: id, typeName: typeName, keyName: keyName)
        // An account's secret is immutable. A metadata update must never overwrite it
        // or include it in the rollback of a failed batch.
        if let existing = try keychainStorage.readData(for: key) {
            guard existing == data else { throw CocoaError(.fileWriteFileExists) }
            try keychainStorage.protectExisting(key, data: data)
            return key
        }
        try keychainStorage.set(value: data, for: key)
        createdKeys[key] = SHA256.hash(data: data)
        return key
    }

    private func recoverStringArray(id: String, typeName: TypeName, keyName: KeyName) throws -> [String]? {
        let string: String? = try recover(id: id, typeName: typeName, keyName: keyName)
        return string?.split(separator: ",").map { String($0) }
    }

    private func recover<T: LosslessStringConvertible>(id: String, typeName: TypeName, keyName: KeyName) throws -> T? {
        let key = secureKey(id: id, typeName: typeName, keyName: keyName)

        do {
            return try keychainStorage.read(for: key)
        } catch let error as KeychainReadError where !error.isUnavailable {
            return nil // a permanent failure is a lost secret, as before; only "unavailable" is worth retrying
        }
    }

    private func recoverData(id: String, typeName: TypeName, keyName: KeyName) throws -> Data? {
        let key = secureKey(id: id, typeName: typeName, keyName: keyName)

        do {
            return try keychainStorage.readData(for: key)
        } catch let error as KeychainReadError where !error.isUnavailable {
            return nil // see `recover`
        }
    }
}

extension AccountStorage {
    struct LoadResult {
        let accounts: [Account]
        let lostRecords: [AccountRecord] // absent, malformed, or KeychainReadError.failed
        let unavailableRecords: [AccountRecord] // KeychainReadError.unavailable: cannot tell yet
    }

    /// A database failure is distinct from an unreadable individual account.
    func loadAccounts() throws -> LoadResult {
        try loadAccounts(records: storage.all())
    }

    func loadAccounts(records: [AccountRecord]) -> LoadResult {
        var accounts = [Account]()
        var lostRecords = [AccountRecord]()
        var unavailableRecords = [AccountRecord]()

        for record in records {
            do {
                if let account = try createAccount(record: record) {
                    accounts.append(account)
                } else {
                    lostRecords.append(record)
                }
            } catch let error as KeychainReadError where error.isUnavailable {
                unavailableRecords.append(record)
            } catch {
                lostRecords.append(record)
            }
        }

        return LoadResult(accounts: accounts, lostRecords: lostRecords, unavailableRecords: unavailableRecords)
    }

    /// Kept for existing callers (including the Stable app's tests): records not loaded for any reason count as lost
    var allAccounts: ([Account], [AccountRecord]) {
        get throws {
            let result = try loadAccounts()
            return (result.accounts, result.lostRecords + result.unavailableRecords)
        }
    }

    func reconcileDuress(level: Int, selected: Set<String>) throws -> [AccountRecord] {
        try Self.withWrite {
            try storage.reconcileDuress(level: level, selected: selected)
        }
    }

    func save(account: Account) throws {
        try save(accounts: [account])
    }

    var hasPendingCleanup: Bool {
        Self.withWrite { !pendingRemovals.isEmpty }
    }

    func retryCleanup() {
        Self.withWrite {
            guard !pendingRemovals.isEmpty, let records = try? storage.all() else { return }
            let owned = Set(records.flatMap { [$0.wordsKey, $0.saltKey, $0.dataKey].compactMap { $0 } })
            for (key, digest) in pendingRemovals {
                do {
                    if !owned.contains(key), let data = try keychainStorage.readData(for: key),
                       SHA256.hash(data: data) == digest
                    {
                        try keychainStorage.removeValue(for: key)
                    }
                    pendingRemovals.removeValue(forKey: key)
                } catch {
                    // Keep the entry for a later recovery pass.
                    continue
                }
            }
        }
    }

    func save(accounts: [Account]) throws {
        try Self.withWrite {
            guard !PasscodeLockManager.invalidationPending else { throw CocoaError(.fileWriteNoPermission) }
            var createdKeys = [String: SHA256.Digest]()
            do {
                let records = try accounts.map { try createRecord(account: $0, createdKeys: &createdKeys) }
                try storage.save(records: records)
                for record in records {
                    for key in [record.wordsKey, record.saltKey, record.dataKey].compactMap({ $0 }) {
                        pendingRemovals.removeValue(forKey: key)
                    }
                }
                retryCleanup()
            } catch {
                pendingRemovals.merge(createdKeys) { _, latest in latest }
                retryCleanup()
                throw error
            }
        }
    }

    func delete(account: Account) throws {
        try Self.withWrite {
            try storage.delete(by: account.id)
            try? clearSecureStorage(account: account)
        }
    }

    func delete(accountId: String) throws {
        try Self.withWrite {
            try storage.delete(by: accountId)
        }
    }

    func clear() throws {
        try Self.withWrite {
            try storage.clear()
        }
    }
}

extension AccountStorage {
    static func secureKey(id: String, typeName: TypeName, keyName: KeyName) -> String {
        "\(typeName.rawValue)_\(id)_\(keyName.rawValue)"
    }

    /// The flag of a record saved before it was stored: whether both seeds of the words are the same.
    static func bip39Compliant(words: [String], salt: String) -> Bool {
        Mnemonic.seed(mnemonic: words, passphrase: salt) == Mnemonic.seedNonStandard(mnemonic: words, passphrase: salt)
    }

    enum TypeName: String {
        case mnemonic
        case passkeyOwned
        case evmPrivateKey
        case trcPrivateKey
        case stellarSecretKey
        case evmAddress = "address"
        case tronAddress
        case tonAddress
        case solanaAddress
        case stellarAccount
        case xrpAddress
        case nearAddress
        case thorChainAddress
        case mayaChainAddress
        case hdExtendedKey
        case btcAddress
        case moneroWatchAccount
        case zcashViewingKey
        case moneroMnemonic
    }

    enum KeyName: String {
        case words
        case salt
        case data
        case credentialID
    }
}
