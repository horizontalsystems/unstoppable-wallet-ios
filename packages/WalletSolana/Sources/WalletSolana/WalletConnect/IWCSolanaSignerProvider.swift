import SolanaKit
import WalletCore

protocol IWCSolanaSignerProvider: AnyObject {
    /// The signer of the active account for off-chain messages, `nil` when it cannot sign or its public key is not stored.
    var signer: (any SolanaKit.ISigner)? { get }
}

class WCSolanaSignerProvider: IWCSolanaSignerProvider {
    private let accountManager: AccountManager
    private let kitManager: SolanaKitManager

    init(accountManager: AccountManager, kitManager: SolanaKitManager) {
        self.accountManager = accountManager
        self.kitManager = kitManager
    }

    var signer: (any SolanaKit.ISigner)? {
        accountManager.activeAccount.flatMap { try? kitManager.signer(account: $0, purpose: .message) }
    }
}
