import Foundation
import MarketKit

struct RawFullBackup {
    var accounts: [RawWalletBackup]
    let watchlistIds: [String]
    let contacts: [BackupContact]
    let settings: SettingsBackup
    let customSyncSources: [EvmSyncSourceRecord]
    /// The plugins' settings sections in their plain form, by key: one per registered `SettingsBackupCapability`
    let pluginSettingsSections: [String: Data]
    let sections: Set<BackupSection>?
    /// Accounts of the file skipped on import because their recovery phrase failed validation; 0 for a backup made here.
    var invalidPhraseCount = 0
}

struct RawWalletBackup {
    let account: Account
    let enabledWallets: [WalletBackup.EnabledWallet]
    /// settings that live in the account data rather than in an enabled wallet: a Monero watch
    /// account's height, which Android writes there and reads from there
    var restoreSettings: [BlockchainType: RestoreSettings] = [:]
}
