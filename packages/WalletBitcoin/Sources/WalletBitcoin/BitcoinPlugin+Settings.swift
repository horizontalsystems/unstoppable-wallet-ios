import Combine
import WalletCore

extension BitcoinPlugin: NetworkSettingsCapability {
    public var networkSettingsUpdated: AnyPublisher<Void, Never> {
        blockchainManager.restoreModeUpdatedPublisher
            .map { _ in () }
            .eraseToAnyPublisher()
    }
}

extension BitcoinPlugin: RestoreModeBackupCapability {
    public var restoreModeBackup: [BtcRestoreModeBackup] {
        blockchainManager.backup
    }

    public func restore(restoreModeBackup: [BtcRestoreModeBackup]) {
        blockchainManager.restore(backup: restoreModeBackup)
    }
}
