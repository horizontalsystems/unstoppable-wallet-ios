import Foundation
import GRDB

struct AccountPublicKeyRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "account_public_keys"

    let accountId: String
    /// The canonical JSON of the `KeyRef`, or `fingerprintKeyRef`.
    let keyRef: String
    let kind: String
    let value: Data

    enum Columns: String, ColumnExpression {
        case accountId, keyRef, kind, value
    }
}

/// Public keys, extended public keys and fingerprints of the accounts, none of which may be logged. An extended public key
/// reveals every address of its account. The fingerprint is an unsalted SHA-512 of the secret, the same value as the id of a
/// backup: it does not reveal the secret, but whoever holds the words and this database can guess a passphrase against it fast.
final class AccountPublicKeyStorage {
    private let database: any DatabaseWriter

    init(database: any DatabaseWriter) throws {
        self.database = database
        try migrator.migrate(database)
    }

    private var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("create AccountPublicKey") { db in
            try db.create(table: AccountPublicKeyRecord.databaseTableName) { t in
                t.column(AccountPublicKeyRecord.Columns.accountId.name, .text).notNull()
                t.column(AccountPublicKeyRecord.Columns.keyRef.name, .text).notNull()
                t.column(AccountPublicKeyRecord.Columns.kind.name, .text).notNull()
                t.column(AccountPublicKeyRecord.Columns.value.name, .blob).notNull()

                t.primaryKey(
                    [AccountPublicKeyRecord.Columns.accountId.name, AccountPublicKeyRecord.Columns.keyRef.name, AccountPublicKeyRecord.Columns.kind.name],
                    onConflict: .replace
                )
            }
        }

        return migrator
    }
}

extension AccountPublicKeyStorage {
    func value(accountId: String, keyRef: String, kind: String) throws -> Data? {
        try database.read { db in
            try AccountPublicKeyRecord
                .filter(AccountPublicKeyRecord.Columns.accountId == accountId)
                .filter(AccountPublicKeyRecord.Columns.keyRef == keyRef)
                .filter(AccountPublicKeyRecord.Columns.kind == kind)
                .fetchOne(db)?
                .value
        }
    }

    func records(accountId: String) throws -> [AccountPublicKeyRecord] {
        try database.read { db in
            try AccountPublicKeyRecord.filter(AccountPublicKeyRecord.Columns.accountId == accountId).fetchAll(db)
        }
    }

    func save(records: [AccountPublicKeyRecord]) throws {
        try database.write { db in
            for record in records {
                try record.insert(db)
            }
        }
    }

    func delete(accountId: String) throws {
        _ = try database.write { db in
            try AccountPublicKeyRecord.filter(AccountPublicKeyRecord.Columns.accountId == accountId).deleteAll(db)
        }
    }

    /// Deletes the rows of the accounts that have no record. Nothing is deleted when the records cannot be read.
    func deleteOrphans() throws {
        try database.write { db in
            try db.execute(sql: """
            DELETE FROM \(AccountPublicKeyRecord.databaseTableName)
            WHERE \(AccountPublicKeyRecord.Columns.accountId.name) NOT IN (SELECT \(AccountRecord.Columns.id.name) FROM \(AccountRecord.databaseTableName))
            """)
        }
    }

    func clear() throws {
        _ = try database.write { db in
            try AccountPublicKeyRecord.deleteAll(db)
        }
    }
}
