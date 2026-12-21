import Foundation
import GRDB

class MerkleTransactionHashStorage {
    private let dbPool: DatabasePool

    init(databaseDirectoryUrl: URL, databaseFileName: String) throws {
        let databaseURL = databaseDirectoryUrl.appendingPathComponent("\(databaseFileName).sqlite")

        // Opened while the EVM kit is created, so a locked database must fail soon.
        var configuration = Configuration()
        configuration.busyMode = .timeout(1)

        dbPool = try DatabasePool(path: databaseURL.path, configuration: configuration)

        try migrator.migrate(dbPool)
    }

    var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("create MerkleTransactionHash") { db in
            try db.create(table: MerkleTransactionHash.databaseTableName) { t in
                t.column(MerkleTransactionHash.Columns.transactionHash.name, .blob).primaryKey(onConflict: .replace)
            }
        }

        return migrator
    }
}

extension MerkleTransactionHashStorage {
    /// The rows that can be read and the number of those that cannot: one that cannot must not hide the others.
    func hashes() throws -> (hashes: [MerkleTransactionHash], skippedCount: Int) {
        try dbPool.read { db in
            let rows = try Row.fetchAll(db, MerkleTransactionHash.all())
            let hashes = rows.compactMap { try? MerkleTransactionHash(row: $0) }
            return (hashes: hashes, skippedCount: rows.count - hashes.count)
        }
    }

    /// Checks one hash without reading the other rows.
    func contains(hash: Data) throws -> Bool {
        try dbPool.read { db in
            try MerkleTransactionHash.filter(MerkleTransactionHash.Columns.transactionHash == hash).fetchCount(db) > 0
        }
    }

    func save(hash: MerkleTransactionHash) throws {
        try dbPool.write { db in
            try hash.save(db)
        }
    }

    /// Deletes `hashes` and returns the number of rows left, in one write
    func remove(_ hashes: [MerkleTransactionHash]) throws -> Int {
        try dbPool.write { db in
            try MerkleTransactionHash.deleteAll(db, keys: hashes.map(\.transactionHash))
            return try MerkleTransactionHash.fetchCount(db)
        }
    }
}
