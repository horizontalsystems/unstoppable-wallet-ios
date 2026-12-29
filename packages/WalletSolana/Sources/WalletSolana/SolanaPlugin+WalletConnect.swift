import WalletCore

extension SolanaPlugin: WalletConnectCapability {
    public func walletConnectContribution(dependencies: WalletConnectDependencies) -> WalletConnectContribution {
        let accountManager = dependencies.accountManager
        let responder = dependencies.responder

        return WalletConnectContribution(
            parsers: [
                WCSolanaTransactionParser(accountProvider: WCSolanaAccountProvider(accountManager: accountManager, kitManager: kitManager)),
                WCSolanaSignMessageParser(),
            ],
            verifiers: [WCSolanaSignMessageVerifier()],
            chainSupports: [WCSolanaChainSupport(address: { [kitManager] in try? kitManager.address(account: $0) })],
            sendHandlerFactories: [
                WCSolanaSendHandlerFactory(solanaKitManager: kitManager, accountManager: accountManager, coinManager: dependencies.coinManager, responder: responder),
            ],
            signMessageHandlers: [WCSolanaSignMessageHandler(signerProvider: WCSolanaSignerProvider(accountManager: accountManager, kitManager: kitManager), responder: responder)]
        )
    }
}
