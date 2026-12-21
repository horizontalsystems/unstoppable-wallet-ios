import WalletCore

/// The birthday height of a Zano wallet, for the host's token page. Meant for the main thread; it is not `Sendable`.
public final class ZanoTokenPageService {
    private let wallet: Wallet
    private let restoreSettingsManager: RestoreSettingsManager
    private let adapterManager: AdapterManager

    init(wallet: Wallet, restoreSettingsManager: RestoreSettingsManager, adapterManager: AdapterManager) {
        self.wallet = wallet
        self.restoreSettingsManager = restoreSettingsManager
        self.adapterManager = adapterManager
    }

    /// The height the wallet scans from; nil when none is stored.
    public var birthdayHeight: Int? {
        restoreSettingsManager.settings(accountId: wallet.account.id, blockchainType: wallet.token.blockchainType).birthdayHeight
    }

    /// Saves the height and rescans from it: the kit and its adapters are recreated. The kit reads 0 or less as the
    /// first block.
    public func set(birthdayHeight: Int) {
        let blockchainType = wallet.token.blockchainType

        // saved first: the recreated kit reads the stored height
        restoreSettingsManager.save(settings: [.birthdayHeight: String(birthdayHeight)], account: wallet.account, blockchainType: blockchainType)
        adapterManager.recreateAdapter(blockchainType: blockchainType)
    }
}

public extension ZanoPlugin {
    /// nil unless `adapter` is a Zano adapter. Every Zano wallet has the Zano page. Requires a bootstrapped plugin.
    func tokenPageService(wallet: Wallet, adapter: IAdapter) -> ZanoTokenPageService? {
        guard adapter is ZanoAdapter else {
            return nil
        }

        return ZanoTokenPageService(wallet: wallet, restoreSettingsManager: restoreSettingsManager, adapterManager: adapterManager)
    }
}
