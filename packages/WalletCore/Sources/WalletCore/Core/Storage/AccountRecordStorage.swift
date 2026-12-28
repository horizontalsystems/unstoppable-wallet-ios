import Foundation
import GRDB

public class AccountRecordStorage {
    private let dbPool: DatabasePool

    public init(dbPool: DatabasePool) {
        self.dbPool = dbPool
    }
}

extension AccountRecordStorage {
    func all() throws -> [AccountRecord] {
        try dbPool.read { db in
            try AccountRecord.fetchAll(db)
        }
    }

    func record(id: String) throws -> AccountRecord? {
        try dbPool.read { db in
            try AccountRecord.filter(AccountRecord.Columns.id == id).fetchOne(db)
        }
    }

    func hasRecords() throws -> Bool {
        try dbPool.read { db in
            try AccountRecord.fetchCount(db) > 0
        }
    }

    /// Reset even records that cannot currently be decoded from the keychain.
    /// Accounts below the active level belong to a different PIN and stay hidden.
    func reconcileDuress(level: Int, selected: Set<String>) throws -> [AccountRecord] {
        try dbPool.write { db in
            let columns = AccountRecord.Columns.self
            try AccountRecord.filter(columns.level > level).updateAll(db, columns.level.set(to: level))
            if !selected.isEmpty {
                let count = try AccountRecord.filter(columns.level == level && selected.contains(columns.id))
                    .updateAll(db, columns.level.set(to: level + 1))
                guard count == selected.count else { throw CocoaError(.fileWriteUnknown) }
            }
            return try AccountRecord.fetchAll(db)
        }
    }

    func save(records: [AccountRecord]) throws {
        _ = try dbPool.write { db in
            for record in records {
                try record.insert(db)
            }
        }
    }

    func delete(by id: String) throws {
        _ = try dbPool.write { db in
            try AccountRecord.filter(AccountRecord.Columns.id == id).deleteAll(db)
        }
    }

    func clear() throws {
        _ = try dbPool.write { db in
            try AccountRecord.deleteAll(db)
        }
    }
}
