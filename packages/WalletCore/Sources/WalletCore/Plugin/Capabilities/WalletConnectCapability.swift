/// What `WCManager` gives a plugin's WalletConnect pieces: the shared services and the responder that answers dApps.
struct WalletConnectDependencies {
    let accountManager: AccountManager
    let coinManager: CoinManager
    let responder: WCResponder
}

/// A plugin's WalletConnect pieces, registered after the built-in ones of each kind, in registry order.
/// The WalletConnect transport (sessions, pairing, the relay) stays in the core.
struct WalletConnectContribution {
    var parsers: [IWCParser]
    var verifiers: [IWCVerifier]
    var chainSupports: [IWCChainSupport]
    var sendHandlerFactories: [IWCSendHandlerFactory]
    var signMessageHandlers: [IWCSignMessageHandler]

    init(
        parsers: [IWCParser] = [], verifiers: [IWCVerifier] = [], chainSupports: [IWCChainSupport] = [], sendHandlerFactories: [IWCSendHandlerFactory] = [],
        signMessageHandlers: [IWCSignMessageHandler] = []
    ) {
        self.parsers = parsers
        self.verifiers = verifiers
        self.chainSupports = chainSupports
        self.sendHandlerFactories = sendHandlerFactories
        self.signMessageHandlers = signMessageHandlers
    }
}

/// Supplies the WalletConnect namespace of the plugin's blockchains: request parsing, verification, signing and sending.
protocol WalletConnectCapability: BlockchainPlugin {
    /// Called once from `WCManager.instance`, after `bootstrap`, on the launch thread, before `Core.instance` is set
    /// (must not read `Core.shared`), and only when the app enables WalletConnect.
    func walletConnectContribution(dependencies: WalletConnectDependencies) -> WalletConnectContribution
}
