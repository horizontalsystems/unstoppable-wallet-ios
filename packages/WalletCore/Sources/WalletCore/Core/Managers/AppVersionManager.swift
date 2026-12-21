import Foundation
import RxRelay
import RxSwift

class AppVersionManager {
    private let systemInfoManager: SystemInfoManager
    private let storage: AppVersionStorage

    func checkVersionUpdate() -> AppVersion? {
        let currentVersion = systemInfoManager.appVersion

        do {
            // first start
            guard let lastVersion = try storage.appVersions().last else {
                try storage.save(appVersions: [currentVersion])
                return nil
            }

            switch currentVersion.change(lastVersion) {
            // show release
            case .version:
                try storage.save(appVersions: [currentVersion])
                return currentVersion
            // just update db
            case .build, .downgrade:
                try storage.save(appVersions: [currentVersion])
            case .none: ()
            }
        } catch {
            // Retry on the next check without presenting an unrecorded update.
            return nil
        }

        return nil
    }

    init(systemInfoManager: SystemInfoManager, storage: AppVersionStorage) {
        self.systemInfoManager = systemInfoManager
        self.storage = storage
    }
}

extension AppVersionManager {
    var currentVersion: AppVersion {
        systemInfoManager.appVersion
    }
}
