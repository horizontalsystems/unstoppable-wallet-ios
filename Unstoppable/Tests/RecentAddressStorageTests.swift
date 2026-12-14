import Foundation
import GRDB
import Testing
@testable import WalletCore

/// The recently sent addresses kept per network: newest first, one row per address, at most three.
struct RecentAddressStorageTests {
    private static func storage() throws -> RecentAddressStorage {
        try storageWithPool().storage
    }

    private static func storageWithPool() throws -> (storage: RecentAddressStorage, dbPool: DatabasePool) {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("recent-address-\(UUID().uuidString).sqlite").path
        let dbPool = try DatabasePool(path: path)
        try dbPool.write { db in
            try RecentAddressStorage.createTable(db: db)
        }
        return (RecentAddressStorage(dbPool: dbPool), dbPool)
    }

    private static func date(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: 1_700_000_000 + seconds)
    }

    @Test func returnsNewestFirst() throws {
        let storage = try Self.storage()

        try storage.save(address: "addr-1", blockchainUid: "ethereum", date: Self.date(1))
        try storage.save(address: "addr-2", blockchainUid: "ethereum", date: Self.date(2))

        #expect(try storage.addresses(blockchainUid: "ethereum") == ["addr-2", "addr-1"])
    }

    @Test func resaveDedupesCaseInsensitivelyAndMovesToFront() throws {
        let (storage, dbPool) = try Self.storageWithPool()

        try storage.save(address: "0xabc", blockchainUid: "ethereum", date: Self.date(1))
        try storage.save(address: "addr-1", blockchainUid: "ethereum", date: Self.date(2))
        try storage.save(address: "addr-2", blockchainUid: "ethereum", date: Self.date(3))
        try storage.save(address: "0xABC", blockchainUid: "ethereum", date: Self.date(4))

        #expect(try storage.addresses(blockchainUid: "ethereum") == ["0xABC", "addr-2", "addr-1"])

        let rows = try dbPool.read { db in
            try RecentAddressRecord.filter(RecentAddressRecord.Columns.blockchainUid == "ethereum").fetchCount(db)
        }
        #expect(rows == 3)
    }

    @Test func returnsOnlyGivenNetwork() throws {
        let storage = try Self.storage()

        try storage.save(address: "addr-eth", blockchainUid: "ethereum", date: Self.date(1))
        try storage.save(address: "addr-btc", blockchainUid: "bitcoin", date: Self.date(2))
        try storage.save(address: "addr-both", blockchainUid: "ethereum", date: Self.date(3))
        try storage.save(address: "addr-both", blockchainUid: "bitcoin", date: Self.date(4))

        #expect(try storage.addresses(blockchainUid: "ethereum") == ["addr-both", "addr-eth"])
        #expect(try storage.addresses(blockchainUid: "bitcoin") == ["addr-both", "addr-btc"])
    }

    @Test func prunesToLimitPerNetwork() throws {
        let (storage, dbPool) = try Self.storageWithPool()

        try storage.save(address: "addr-btc", blockchainUid: "bitcoin", date: Self.date(0))
        for index in 1 ... 5 {
            try storage.save(address: "addr-\(index)", blockchainUid: "ethereum", date: Self.date(TimeInterval(index)))
        }

        #expect(RecentAddressStorage.limit == 3)
        #expect(try storage.addresses(blockchainUid: "ethereum") == ["addr-5", "addr-4", "addr-3"])
        #expect(try storage.addresses(blockchainUid: "bitcoin") == ["addr-btc"])

        // the older rows are deleted, not only left out of the read; another network's rows are not pruned with them
        let rowCount = { (blockchainUid: String) in
            try dbPool.read { db in
                try RecentAddressRecord.filter(RecentAddressRecord.Columns.blockchainUid == blockchainUid).fetchCount(db)
            }
        }
        #expect(try rowCount("ethereum") == RecentAddressStorage.limit)
        #expect(try rowCount("bitcoin") == 1)
    }
}
