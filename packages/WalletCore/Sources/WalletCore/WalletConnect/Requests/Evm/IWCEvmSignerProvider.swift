import EvmKit

protocol IWCEvmSignerProvider: AnyObject {
    func signer(chainId: Int, purpose: SigningContext.Purpose) throws -> ExternalSigner?
}

class WCEvmSignerProvider: IWCEvmSignerProvider {
    private let evmBlockchainManager: EvmBlockchainManager
    private let accountManager: AccountManager

    init(evmBlockchainManager: EvmBlockchainManager, accountManager: AccountManager) {
        self.evmBlockchainManager = evmBlockchainManager
        self.accountManager = accountManager
    }

    func signer(chainId: Int, purpose: SigningContext.Purpose) throws -> ExternalSigner? {
        try accountManager.activeAccount.flatMap { try evmBlockchainManager.kitWrapper(chainId: chainId, account: $0)?.externalSigner(purpose: purpose) }
    }
}
