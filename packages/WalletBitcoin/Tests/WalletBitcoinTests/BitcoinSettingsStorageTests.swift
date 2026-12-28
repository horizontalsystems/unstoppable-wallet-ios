import Combine
import Foundation
import GRDB
import MarketKit
import Testing
@testable import WalletBitcoin
@testable import WalletCore

/// The stored names of the Bitcoin settings: wallets in the field have them on disk, and a backup carries them to Android.
struct BitcoinSettingsStorageTests {
    /// One kit for the suite: every instance opens the same database file. It is never synced, so it does no networking.
    private static let marketKit = Result { try MarketKit.Kit.instance(hsApiBaseUrl: "http://localhost") }

    private let recordStorage: BlockchainSettingRecordStorage
    private let manager: BtcBlockchainManager

    init() throws {
        let dbURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("bitcoin-settings-tests-\(UUID().uuidString).sqlite")
        let pool = try DatabasePool(path: dbURL.path)

        try pool.write { db in
            try db.create(table: BlockchainSettingRecord.databaseTableName) { t in
                t.column(BlockchainSettingRecord.Columns.blockchainUid.name, .text).notNull()
                t.column(BlockchainSettingRecord.Columns.key.name, .text).notNull()
                t.column(BlockchainSettingRecord.Columns.value.name, .text).notNull()

                t.primaryKey([BlockchainSettingRecord.Columns.blockchainUid.name, BlockchainSettingRecord.Columns.key.name], onConflict: .replace)
            }
        }

        recordStorage = try BlockchainSettingRecordStorage(dbPool: pool)
        manager = try BtcBlockchainManager(marketKit: Self.marketKit.get(), storage: BlockchainSettingsStorage(storage: recordStorage))
    }

    @Test(arguments: [(BtcRestoreMode.blockchair, "blockchair"), (.hybrid, "hybrid"), (.blockchain, "blockchain")])
    func restoreModeRecord(mode: BtcRestoreMode, value: String) throws {
        manager.save(restoreMode: mode, blockchainType: .litecoin)

        #expect(try storedValue(.litecoin, key: "btc-restore") == value)
    }

    @Test(arguments: [(TransactionDataSortMode.shuffle, "shuffle"), (.bip69, "bip69")])
    func sortModeRecord(mode: TransactionDataSortMode, value: String) throws {
        manager.save(transactionSortMode: mode, blockchainType: .bitcoin)

        #expect(try storedValue(.bitcoin, key: "btc-transaction-sort") == value)
    }

    @Test(arguments: [(true, "true"), (false, "false")])
    func rbfRecord(enabled: Bool, value: String) throws {
        manager.save(rbfEnabled: enabled, blockchainType: .bitcoin)

        #expect(try storedValue(.bitcoin, key: "btc-transaction-rbf") == value)
    }

    @Test func recordsOfEarlierVersionsAreRead() throws {
        try recordStorage.save(record: BlockchainSettingRecord(blockchainUid: "bitcoin", key: "btc-restore", value: "blockchain"))
        try recordStorage.save(record: BlockchainSettingRecord(blockchainUid: "bitcoin", key: "btc-transaction-sort", value: "bip69"))
        try recordStorage.save(record: BlockchainSettingRecord(blockchainUid: "bitcoin", key: "btc-transaction-rbf", value: "false"))

        #expect(manager.restoreMode(blockchainType: .bitcoin) == .blockchain)
        #expect(manager.transactionSortMode(blockchainType: .bitcoin) == .bip69)
        #expect(!manager.transactionRbfEnabled(blockchainType: .bitcoin))
    }

    @Test func defaults() {
        for type in [BlockchainType.bitcoin, .bitcoinCash, .litecoin] {
            #expect(manager.restoreMode(blockchainType: type) == .blockchair)
        }
        for type in [BlockchainType.ecash, .dash] {
            #expect(manager.restoreMode(blockchainType: type) == .hybrid)
        }

        #expect(manager.transactionSortMode(blockchainType: .bitcoin) == .shuffle)
        #expect(manager.transactionRbfEnabled(blockchainType: .bitcoin))
    }

    @Test func backupRoundTrip() throws {
        manager.save(restoreMode: .blockchain, blockchainType: .dash)
        manager.save(transactionSortMode: .bip69, blockchainType: .dash)

        let data = try JSONEncoder().encode(manager.backup)
        let entries = try #require(try JSONSerialization.jsonObject(with: data) as? [[String: String]])
        #expect(entries.map { $0["blockchain_type_id"] } == ["bitcoin", "bitcoin-cash", "ecash", "litecoin", "dash"])
        #expect(entries.last == ["blockchain_type_id": "dash", "restore_mode": "blockchain", "sort_mode": "bip69"])

        manager.save(restoreMode: .hybrid, blockchainType: .dash)
        manager.save(transactionSortMode: .shuffle, blockchainType: .dash)
        try manager.restore(backup: JSONDecoder().decode([BtcRestoreModeBackup].self, from: data))

        #expect(manager.restoreMode(blockchainType: .dash) == .blockchain)
        #expect(manager.transactionSortMode(blockchainType: .dash) == .bip69)
    }

    @Test func restoreModeOfAnotherFamilyIsIgnored() throws {
        var emitted = [BlockchainType]()
        let cancellable = manager.restoreModeUpdatedPublisher.sink { emitted.append($0) }
        defer { cancellable.cancel() }

        manager.save(restoreMode: .blockchain, blockchainType: .solana)

        #expect(try storedValue(.solana, key: "btc-restore") == nil)
        #expect(emitted.isEmpty)
    }

    @Test func unsupportedRestoreModeIsIgnoredByService() throws {
        var emitted = [BlockchainType]()
        let cancellable = manager.restoreModeUpdatedPublisher.sink { emitted.append($0) }
        defer { cancellable.cancel() }

        BitcoinRestoreSettingsService(blockchainManager: manager).save(restoreMode: .blockchair, blockchainType: .dash)

        #expect(try storedValue(.dash, key: "btc-restore") == nil)
        #expect(emitted.isEmpty)
    }

    private func storedValue(_ blockchainType: BlockchainType, key: String) throws -> String? {
        try recordStorage.record(blockchainUid: blockchainType.uid, key: key)?.value
    }
}
