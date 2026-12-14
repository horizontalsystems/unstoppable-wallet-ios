import Foundation
import GRDB

/// The newest addresses sent to on each network, at most `limit` per network. Sendable: it holds only the database
/// pool, so a background task can write through it
final class RecentAddressStorage: Sendable {
    static let limit = 3

    private let dbPool: DatabasePool

    init(dbPool: DatabasePool) {
        self.dbPool = dbPool
    }

    /// The table, as the "Create RecentAddressRecord" migration of `StorageMigrator` creates it
    static func createTable(db: Database) throws {
        try db.create(table: RecentAddressRecord.databaseTableName) { t in
            t.column(RecentAddressRecord.Columns.blockchainUid.name, .text).notNull()
            t.column(RecentAddressRecord.Columns.addressKey.name, .text).notNull()
            t.column(RecentAddressRecord.Columns.address.name, .text).notNull()
            t.column(RecentAddressRecord.Columns.timestamp.name, .double).notNull()

            t.primaryKey([RecentAddressRecord.Columns.blockchainUid.name, RecentAddressRecord.Columns.addressKey.name], onConflict: .replace)
        }
    }

    /// The network's rows, newest first. Equal timestamps fall back to the insertion order: a replaced row is
    /// inserted anew
    private static func newestFirst(blockchainUid: String) -> QueryInterfaceRequest<RecentAddressRecord> {
        RecentAddressRecord
            .filter(RecentAddressRecord.Columns.blockchainUid == blockchainUid)
            .order(RecentAddressRecord.Columns.timestamp.desc, Column("rowid").desc)
    }
}

extension RecentAddressStorage {
    /// Saves the address as the newest of its network (a repeated address moves to the front), then drops the
    /// network's rows beyond `limit`
    func save(address: String, blockchainUid: String, date: Date = Date()) throws {
        try dbPool.write { db in
            try RecentAddressRecord(blockchainUid: blockchainUid, address: address, timestamp: date.timeIntervalSince1970).insert(db)

            let stale = try Self.newestFirst(blockchainUid: blockchainUid)
                .limit(-1, offset: Self.limit)
                .fetchAll(db)

            for record in stale {
                try record.delete(db)
            }
        }
    }

    /// The network's addresses, newest first, at most `limit`
    func addresses(blockchainUid: String) throws -> [String] {
        try dbPool.read { db in
            try Self.newestFirst(blockchainUid: blockchainUid)
                .limit(Self.limit)
                .fetchAll(db)
                .map(\.address)
        }
    }
}
