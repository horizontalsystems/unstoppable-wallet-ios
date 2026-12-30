import WalletCore

extension StellarPlugin: WalletConnectCapability {
    public func walletConnectContribution(dependencies: WalletConnectDependencies) -> WalletConnectContribution {
        WalletConnectContribution(
            parsers: [WCStellarTransactionParser()],
            chainSupports: [WCStellarChainSupport(accountId: { [kitManager] in try? kitManager.accountId(account: $0) })],
            sendHandlerFactories: [
                WCStellarSendHandlerFactory(stellarKitManager: kitManager, accountManager: dependencies.accountManager, coinManager: dependencies.coinManager, responder: dependencies.responder),
            ]
        )
    }
}
