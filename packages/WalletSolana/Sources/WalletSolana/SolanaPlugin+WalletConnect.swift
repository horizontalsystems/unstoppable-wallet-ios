import WalletCore

extension SolanaPlugin: WalletConnectCapability {
    public func walletConnectContribution(dependencies: WalletConnectDependencies) -> WalletConnectContribution {
        let accountManager = dependencies.accountManager
        let responder = dependencies.responder

        return WalletConnectContribution(
            parsers: [
                WCSolanaTransactionParser(accountProvider: WCSolanaAccountProvider(accountManager: accountManager)),
                WCSolanaSignMessageParser(),
            ],
            verifiers: [WCSolanaSignMessageVerifier()],
            chainSupports: [WCSolanaChainSupport()],
            sendHandlerFactories: [
                WCSolanaSendHandlerFactory(solanaKitManager: kitManager, accountManager: accountManager, coinManager: dependencies.coinManager, responder: responder),
            ],
            signMessageHandlers: [WCSolanaSignMessageHandler(signerProvider: WCSolanaSignerProvider(accountManager: accountManager), responder: responder)]
        )
    }
}
