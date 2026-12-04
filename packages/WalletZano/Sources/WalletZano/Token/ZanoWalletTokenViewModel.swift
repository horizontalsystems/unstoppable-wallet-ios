import Combine
import WalletCore

class ZanoWalletTokenViewModel: ObservableObject {
    private let restoreSettingsManager: RestoreSettingsManager
    private let adapterManager: AdapterManager

    let wallet: Wallet

    @Published var birthdayHeight: Int

    init(wallet: Wallet, restoreSettingsManager: RestoreSettingsManager, adapterManager: AdapterManager) {
        self.wallet = wallet
        self.restoreSettingsManager = restoreSettingsManager
        self.adapterManager = adapterManager

        // A wallet enabled without a stored height still syncs from somewhere (the kit takes 0);
        // showing that height keeps the rescan entry point reachable for it.
        birthdayHeight = restoreSettingsManager.settings(accountId: wallet.account.id, blockchainType: wallet.token.blockchainType).birthdayHeight ?? 0
    }
}

extension ZanoWalletTokenViewModel {
    /// Saves the new height and rescans from it: the kit and its adapters are recreated.
    func onChange(birthdayHeight: Int) {
        let blockchainType = wallet.token.blockchainType
        restoreSettingsManager.save(settings: [.birthdayHeight: String(birthdayHeight)], account: wallet.account, blockchainType: blockchainType)
        self.birthdayHeight = birthdayHeight

        adapterManager.recreateAdapter(blockchainType: blockchainType)
    }
}
