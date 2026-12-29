import WalletCore

class WCSolanaAccountProvider: ICurrentAddressProvider {
    private let accountManager: AccountManager
    private let kitManager: SolanaKitManager

    init(accountManager: AccountManager, kitManager: SolanaKitManager) {
        self.accountManager = accountManager
        self.kitManager = kitManager
    }

    var address: String? {
        accountManager.activeAccount.flatMap { try? kitManager.address(account: $0) }
    }
}
