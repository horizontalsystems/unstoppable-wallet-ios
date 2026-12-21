import GRDB

class AppVersionRecordStorage {
    private let dbPool: DatabasePool

    init(dbPool: DatabasePool) {
        self.dbPool = dbPool
    }
}

extension AppVersionRecordStorage {
    func appVersionRecords() throws -> [AppVersionRecord] {
        try dbPool.read { db in
            try AppVersionRecord.fetchAll(db)
        }
    }

    func save(appVersionRecords: [AppVersionRecord]) throws {
        try dbPool.write { db in
            for record in appVersionRecords {
                try record.insert(db)
            }
        }
    }
}
