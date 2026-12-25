import Foundation

/// Supplies the plugin's entries of the full backup's `btc_modes` list: the restore source and the transaction sort
/// mode of each of its blockchains. The key and the shape are fixed by the backup's wire format, which Android reads
/// too, and the list is restored with the preferences, unlike a section of `SettingsBackupCapability`.
/// Every member is called on the thread of the backup or restore flow that calls it.
public protocol RestoreModeBackupCapability: BlockchainPlugin {
    /// The current modes, one entry for each blockchain. Entries for blockchains outside the plugin's `descriptors` are
    /// dropped.
    var restoreModeBackup: [BtcRestoreModeBackup] { get }
    /// Applies the modes of a backup. It gets the whole list, so it skips the entries of blockchains it does not own
    /// and the values it does not know.
    func restore(restoreModeBackup: [BtcRestoreModeBackup])
}
