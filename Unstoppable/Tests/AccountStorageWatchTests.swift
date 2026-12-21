import Foundation
import GRDB
import HsToolKit
import Testing
@testable import WalletCore

/// THORChain and Maya watch accounts survive a restart: saved by one AccountStorage, read back by a new one on the
/// same database. They keep the address in the record itself, so the keychain is never touched.
struct AccountStorageWatchTests {
    @Test func migratedStellarProtectionSurvivesFailedSave() throws {
        let backend = FakeKeychainBackend()
        let keychain = KeychainStorage(backend: backend, logger: Logger(minLogLevel: .error))
        let database = try Self.dbPool()
        let storage = AccountStorage(keychainStorage: keychain, storage: AccountRecordStorage(dbPool: database))
        let account = Self.account(id: "legacy", type: .stellarSecretKey(secretSeed: "fixture"))
        let key = "stellarSecretKey_legacy_data"
        try backend.set("fixture", key: key)
        backend.clearWrites()
        backend.keyWriteErrors = [key: CocoaError(.fileWriteNoPermission)]
        #expect(throws: Error.self) { try storage.save(account: account) }
        #expect(!backend.isProtected(key))
        #expect(backend.storedString(key) == "fixture")

        backend.keyWriteErrors = [:]
        let other = Self.account(id: "second", type: .stellarSecretKey(secretSeed: "second-fixture"))
        backend.keyWriteErrors = ["stellarSecretKey_second_data": CocoaError(.fileWriteNoPermission)]
        #expect(throws: Error.self) { try storage.save(accounts: [account, other]) }
        #expect(backend.isProtected(key))
        #expect(backend.storedString(key) == "fixture")
        #expect(backend.writtenKeys.isEmpty)
        try storage.save(account: account)
        #expect(backend.writtenKeys.isEmpty)
    }

    @Test func thorChainAndMayaWatchAccountsSurviveRestart() throws {
        let dbPool = try Self.dbPool()
        let thor = Self.account(id: "thor-watch", type: .thorChainAddress(address: "thor1le9eykyndunax8k24w8fykd8ndx35w2h27c008"))
        let maya = Self.account(id: "maya-watch", type: .mayaChainAddress(address: "maya1le9eykyndunax8k24w8fykd8ndx35w2h2fxreh"))

        let storage = Self.storage(dbPool: dbPool)
        try storage.save(account: thor)
        try storage.save(account: maya)

        let (accounts, lostRecords) = try Self.storage(dbPool: dbPool).allAccounts

        #expect(lostRecords.isEmpty)
        #expect(accounts.first { $0.id == thor.id }?.type == thor.type)
        #expect(accounts.first { $0.id == maya.id }?.type == maya.type)
    }

    /// A Zcash viewing key, unlike the address types above, lives in the keychain: it survives a restart and leaves the
    /// keychain with its account.
    @Test func zcashViewingKeySurvivesRestartAndLeavesWithItsAccount() throws {
        let dbPool = try Self.dbPool()
        let account = Self.account(id: "zcash-watch-\(UUID().uuidString)", type: .zcashViewingKey(ufvk: ZcashViewingKeyAccountTests.ufvk))
        let keychainKey = "zcashViewingKey_\(account.id)_data"

        try Self.storage(dbPool: dbPool).save(account: account)

        let (accounts, lostRecords) = try Self.storage(dbPool: dbPool).allAccounts
        #expect(lostRecords.isEmpty)
        #expect(accounts.first { $0.id == account.id }?.type == account.type)
        #expect((Self.keychain.value(for: keychainKey) as String?) == ZcashViewingKeyAccountTests.ufvk)

        try Self.storage(dbPool: dbPool).delete(account: account)

        #expect((Self.keychain.value(for: keychainKey) as String?) == nil)
    }
}

extension AccountStorageWatchTests {
    private static let keychain = KeychainStorage(service: "account-storage-watch-tests", logger: Logger(minLogLevel: .error))

    private static func storage(dbPool: DatabasePool) -> AccountStorage {
        AccountStorage(keychainStorage: keychain, storage: AccountRecordStorage(dbPool: dbPool))
    }

    /// The table as StorageMigrator leaves it; the migrator itself touches the app keychain, so it is not run here
    private static func dbPool() throws -> DatabasePool {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("account-storage-watch-tests-\(UUID().uuidString).sqlite").path
        let dbPool = try DatabasePool(path: path)

        try dbPool.write { db in
            try db.create(table: AccountRecord.databaseTableName) { t in
                t.column(AccountRecord.Columns.id.name, .text).notNull().primaryKey()
                t.column(AccountRecord.Columns.level.name, .integer).notNull()
                t.column(AccountRecord.Columns.name.name, .text).notNull()
                t.column(AccountRecord.Columns.type.name, .text).notNull()
                t.column(AccountRecord.Columns.origin.name, .text).notNull()
                t.column(AccountRecord.Columns.backedUp.name, .boolean).notNull()
                t.column(AccountRecord.Columns.fileBackedUp.name, .boolean).notNull()
                t.column(AccountRecord.Columns.wordsKey.name, .text)
                t.column(AccountRecord.Columns.saltKey.name, .text)
                t.column(AccountRecord.Columns.dataKey.name, .text)
                t.column(AccountRecord.Columns.bip39Compliant.name, .boolean)
            }
        }

        return dbPool
    }

    private static func account(id: String, type: AccountType) -> Account {
        Account(id: id, level: 0, name: id, type: type, origin: .restored, backedUp: true, fileBackedUp: false)
    }
}
