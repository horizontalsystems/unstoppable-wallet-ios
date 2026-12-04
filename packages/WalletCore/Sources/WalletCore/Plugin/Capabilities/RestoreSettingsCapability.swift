import MarketKit

/// Supplies the restore-settings handlers and the restore-setting values of the plugin's blockchains.
///
/// Handler lists are constants: they are read before `bootstrap`, from an un-bootstrapped instance.
public protocol RestoreSettingsCapability: BlockchainPlugin {
    var restoreSettingsHandlers: [RestoreSettingsHandler.Type] { get }

    /// The heights and dates of a blockchain whose wallets scan from a birthday height; nil when it has none.
    /// Pure; called on the main thread.
    func birthdayInputProvider(blockchainType: BlockchainType) -> IBirthdayInputProvider?
    /// The value a wallet created now gets for the setting; nil when the plugin has none for it.
    /// Pure; called on any thread.
    func createdAccountValue(type: RestoreSettingType, blockchainType: BlockchainType) -> String?
}

public extension RestoreSettingsCapability {
    func birthdayInputProvider(blockchainType _: BlockchainType) -> IBirthdayInputProvider? {
        nil
    }

    func createdAccountValue(type _: RestoreSettingType, blockchainType _: BlockchainType) -> String? {
        nil
    }
}
