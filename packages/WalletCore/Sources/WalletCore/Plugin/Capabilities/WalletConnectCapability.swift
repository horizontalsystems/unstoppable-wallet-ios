/// What `WCManager` gives a plugin's WalletConnect pieces: the shared services and the responder that answers dApps.
public struct WalletConnectDependencies {
    public let accountManager: AccountManager
    public let coinManager: CoinManager
    public let responder: WCResponder
}

/// A plugin's WalletConnect pieces, registered after the built-in ones of each kind, in registry order.
/// The WalletConnect transport (sessions, pairing, the relay) stays in the core.
public struct WalletConnectContribution {
    public var parsers: [IWCParser]
    public var verifiers: [IWCVerifier]
    public var chainSupports: [IWCChainSupport]
    public var sendHandlerFactories: [IWCSendHandlerFactory]
    public var signMessageHandlers: [IWCSignMessageHandler]

    public init(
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
public protocol WalletConnectCapability: BlockchainPlugin {
    /// Called once from `WCManager.instance`, after `bootstrap`, on the launch thread, before `Core.instance` is set
    /// (must not read `Core.shared`), and only when the app enables WalletConnect.
    func walletConnectContribution(dependencies: WalletConnectDependencies) -> WalletConnectContribution
}
