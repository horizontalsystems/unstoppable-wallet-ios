import Foundation
import MarketKit

public class RestoreSettingsManager {
    private let storage: RestoreSettingsStorage

    public init(storage: RestoreSettingsStorage) {
        self.storage = storage
    }
}

extension RestoreSettingsManager {
    public func settings(accountId: String, blockchainType: BlockchainType) -> RestoreSettings {
        (try? readSettings(accountId: accountId, blockchainType: blockchainType)) ?? [:]
    }

    /// Only used for freshly generated IDs before the accounts have been committed.
    func stagingSettings(for accounts: [Account], commit: () throws -> Void) rethrows {
        do {
            try commit()
        } catch {
            for account in accounts {
                try? storage.deleteAllRestoreSettings(accountId: account.id)
            }
            throw error
        }
    }

    func readSettings(accountId: String, blockchainType: BlockchainType) throws -> RestoreSettings {
        let records = try storage.restoreSettings(accountId: accountId, blockchainUid: blockchainType.uid)

        var settings = RestoreSettings()

        for record in records {
            if let type = RestoreSettingType(rawValue: record.key) {
                settings[type] = record.value
            }
        }

        return settings
    }

    func accountSettingsInfo(account: Account) -> [(BlockchainType, RestoreSettingType, String)] {
        let records = (try? storage.restoreSettings(accountId: account.id)) ?? []

        return records.compactMap { record in
            guard let settingType = RestoreSettingType(rawValue: record.key) else {
                return nil
            }
            let blockchainType = BlockchainType(uid: record.blockchainUid)

            return (blockchainType, settingType, record.value)
        }
    }

    public func save(settings: RestoreSettings, account: Account, blockchainType: BlockchainType) {
        try? persist(settings: settings, account: account, blockchainType: blockchainType)
    }

    func persist(settings: RestoreSettings, account: Account, blockchainType: BlockchainType) throws {
        let records = settings.map { type, value in
            RestoreSettingRecord(accountId: account.id, blockchainUid: blockchainType.uid, key: type.rawValue, value: value)
        }

        try storage.save(restoreSettingRecords: records)
    }

    /// Enabling a chain that needs restore settings without recording them leaves the adapter
    /// on its worst-case fallback (a restored account scans Zcash from Sapling activation).
    /// Flows that ask the user save their values before the wallet, so this only fills gaps
    /// with the "wallet is new" defaults.
    func saveDefaultSettingsIfNeeded(account: Account, blockchainType: BlockchainType) {
        guard let existingSettings = try? readSettings(accountId: account.id, blockchainType: blockchainType) else { return }
        var defaultSettings = RestoreSettings()

        for type in blockchainType.restoreSettingTypes where existingSettings[type] == nil {
            defaultSettings[type] = type.createdAccountValue(blockchainType: blockchainType)
        }

        if !defaultSettings.isEmpty {
            save(settings: defaultSettings, account: account, blockchainType: blockchainType)
        }
    }
}

public enum RestoreSettingType: String {
    case birthdayHeight = "birthday_height"
    case nearAccountId = "near_account_id"

    /// The plugin's value for a new account, nil without one (a new phrase controls only its implicit NEAR account).
    func createdAccountValue(blockchainType: BlockchainType) -> String? {
        Core.instance?.registry.restoreSettingsCapability(for: blockchainType)?.createdAccountValue(type: self, blockchainType: blockchainType)
    }

    func title(coin: Coin) -> String {
        switch self {
        case .birthdayHeight: return "restore_setting.birthday_height".localized(coin.code)
        case .nearAccountId: return coin.code
        }
    }
}

public typealias RestoreSettings = [RestoreSettingType: String]

public extension RestoreSettings {
    var birthdayHeight: Int? {
        // a negative value would trap in UInt64() when an adapter starts; treat it as absent
        self[.birthdayHeight].flatMap { Int($0) }.flatMap { $0 >= 0 ? $0 : nil }
    }
}
