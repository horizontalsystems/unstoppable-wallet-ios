import GRDB

public class RestoreSettingsStorage {
    private let dbPool: DatabasePool

    public init(dbPool: DatabasePool) {
        self.dbPool = dbPool
    }
}

extension RestoreSettingsStorage {
    func restoreSettings(accountId: String, blockchainUid: String) throws -> [RestoreSettingRecord] {
        try dbPool.read { db in
            try RestoreSettingRecord.filter(RestoreSettingRecord.Columns.accountId == accountId && RestoreSettingRecord.Columns.blockchainUid == blockchainUid).fetchAll(db)
        }
    }

    func restoreSettings(accountId: String) throws -> [RestoreSettingRecord] {
        try dbPool.read { db in
            try RestoreSettingRecord.filter(RestoreSettingRecord.Columns.accountId == accountId).fetchAll(db)
        }
    }

    func save(restoreSettingRecords: [RestoreSettingRecord]) throws {
        _ = try dbPool.write { db in
            for record in restoreSettingRecords {
                try record.insert(db)
            }
        }
    }

    func deleteAllRestoreSettings(accountId: String) throws {
        _ = try dbPool.write { db in
            try RestoreSettingRecord.filter(RestoreSettingRecord.Columns.accountId == accountId).deleteAll(db)
        }
    }
}
