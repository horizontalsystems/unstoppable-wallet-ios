import WalletCore

extension StellarPlugin: WalletConnectCapability {
    public func walletConnectContribution(dependencies: WalletConnectDependencies) -> WalletConnectContribution {
        WalletConnectContribution(
            parsers: [WCStellarTransactionParser()],
            chainSupports: [WCStellarChainSupport()],
            sendHandlerFactories: [
                WCStellarSendHandlerFactory(stellarKitManager: kitManager, accountManager: dependencies.accountManager, coinManager: dependencies.coinManager, responder: dependencies.responder),
            ]
        )
    }
}
