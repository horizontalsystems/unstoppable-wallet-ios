import RxSwift

class AppVersionStorage {
    private let storage: AppVersionRecordStorage

    init(storage: AppVersionRecordStorage) {
        self.storage = storage
    }
}

extension AppVersionStorage {
    func appVersions() throws -> [AppVersion] {
        try storage.appVersionRecords().compactMap {
            AppVersion(version: $0.version, build: $0.build, date: $0.date)
        }
    }

    func save(appVersions: [AppVersion]) throws {
        let records = appVersions.map {
            AppVersionRecord(version: $0.version, build: $0.build, date: $0.date)
        }
        try storage.save(appVersionRecords: records)
    }
}
