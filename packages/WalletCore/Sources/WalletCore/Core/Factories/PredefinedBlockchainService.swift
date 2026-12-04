import MarketKit

class PredefinedBlockchainService {
    private let restoreSettingsManager: RestoreSettingsManager

    init(restoreSettingsManager: RestoreSettingsManager) {
        self.restoreSettingsManager = restoreSettingsManager
    }
}

extension PredefinedBlockchainService {
    func prepareNew(account: Account, blockchainType: BlockchainType) {
        var restoreSettings: RestoreSettings = [:]

        if blockchainType.restoreSettingTypes.contains(.birthdayHeight),
           let birthdayHeight = RestoreSettingType.birthdayHeight.createdAccountValue(blockchainType: blockchainType)
        {
            restoreSettings[.birthdayHeight] = birthdayHeight
        }

        if !restoreSettings.isEmpty {
            restoreSettingsManager.save(settings: restoreSettings, account: account, blockchainType: blockchainType)
        }
    }
}
