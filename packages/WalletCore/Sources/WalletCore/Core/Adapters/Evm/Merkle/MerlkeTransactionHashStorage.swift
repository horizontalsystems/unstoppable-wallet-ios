import Foundation
import GRDB

class MerkleTransactionHashStorage {
    private let dbPool: DatabasePool

    init(databaseDirectoryUrl: URL, databaseFileName: String) throws {
        let databaseURL = databaseDirectoryUrl.appendingPathComponent("\(databaseFileName).sqlite")

        dbPool = try DatabasePool(path: databaseURL.path)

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
    func hashes() throws -> [MerkleTransactionHash] {
        try dbPool.read { db in
            try MerkleTransactionHash.fetchAll(db)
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
