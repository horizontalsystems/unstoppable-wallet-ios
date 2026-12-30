import Combine
import MarketKit
import WalletCore

/// Stellar and its classic assets.
public final class StellarPlugin: BlockchainPlugin, SendCapability {
    private struct State {
        let context: PluginContext
        let kitManager: StellarKitManager
    }

    public let id = "stellar"
    public let descriptors = [
        BlockchainDescriptor(
            type: .stellar,
            family: "stellar",
            order: 14,
            // a Stellar text memo
            memo: MemoPolicy(type: .onChainPublic, maxBytes: 28, ridesOpReturn: false),
            uriScheme: "stellar",
            blockTime: 5,
            description: "Stellar",
            removesUriScheme: true,
            // the private send provider delivers no memo with the payout, which exchanges here mostly need
            flags: [.singleTransactionSource, .transactionContactFilter, .phishingCheck, .privateSendUnsupported],
            // the largest amount the network holds: a trust line with this limit has no cap
            unlimitedTokenValue: StellarAdapter.maxValue
        ),
    ]

    // Handler lists are constants, independent of `bootstrap` (tests read them unbootstrapped); `Core.init` reads them after it.
    public let sendHandlers: [SendHandler.Type] = [StellarSendHandler.self]
    public let preSendHandlers: [PreSendHandler.Type] = [StellarPreSendHandler.self]
    public let swapBroadcasters: [ISwapBroadcasterType.Type] = [StellarSwapBroadcaster.self]

    private var state: State?

    public init() {}

    private var bootstrapped: State {
        guard let state else {
            preconditionFailure("StellarPlugin is not bootstrapped")
        }
        return state
    }

    var kitManager: StellarKitManager {
        bootstrapped.kitManager
    }

    var adapterManager: AdapterManager {
        bootstrapped.context.adapterManager
    }

    var accountManager: AccountManager {
        bootstrapped.context.accountManager
    }

    var coinManager: CoinManager {
        bootstrapped.context.coinManager
    }

    var secretExporter: any IAccountSecretExporter {
        bootstrapped.context.secretExporter
    }

    public func bootstrap(context: PluginContext) throws {
        let kitManager = StellarKitManager(
            restoreStateManager: context.restoreStateManager, walletManager: context.walletManager,
            appLabel: context.appLabel, autoEnableTokensOnReceive: context.autoEnableTokensOnReceive,
            signingKeyProvider: { [context] in try context.signingKey(account: $0, key: $1, blockchainType: .stellar) }
        )

        state = State(context: context, kitManager: kitManager)
    }
}

extension StellarPlugin {
    /// For the static handler factories of this package, which run after launch.
    /// The one place of the Stellar code that reads the shared `Core`: the static factories (`SendHandler.instance(sendData:)`
    /// and its siblings) are class methods with no injection point.
    static var shared: StellarPlugin {
        guard let plugin = Core.shared.registry.plugin(StellarPlugin.self) else {
            preconditionFailure("StellarPlugin is not registered")
        }
        return plugin
    }
}

extension StellarPlugin: AdapterCapability {
    public func adapter(wallet: Wallet) -> IAdapter? {
        // the token type is checked first: no kit is created for a token that is not Stellar's
        guard let asset = wallet.token.type.stellarAsset, let stellarKit = try? kitManager.stellarKit(account: wallet.account) else {
            return nil
        }

        return StellarAdapter(stellarKit: stellarKit, asset: asset)
    }

    public func transactionsAdapter(source: TransactionSource, walletAdapter _: IAdapter) -> ITransactionsAdapter? {
        let state = bootstrapped
        let query = TokenQuery(blockchainType: .stellar, tokenType: .native)

        if let stellarKit = state.kitManager.stellarKit, let baseToken = try? state.context.coinManager.token(query: query) {
            return StellarTransactionAdapter(stellarKit: stellarKit, source: source, baseToken: baseToken, coinManager: state.context.coinManager, spamWrapper: state.context.spamWrapper)
        }

        return nil
    }

    /// Stellar has no runtime source switch, so its adapters are never invalidated.
    public var adaptersInvalidated: AnyPublisher<BlockchainType, Never> {
        Empty<BlockchainType, Never>().eraseToAnyPublisher()
    }

    public func refreshAll() {
        kitManager.stellarKit?.sync()
    }

    /// The adapters refresh through the kit they share.
    public func refresh(wallet _: Wallet, adapter _: IAdapter?) {
        kitManager.stellarKit?.sync()
    }
}

extension StellarPlugin: LifecycleCapability {
    /// The kit's live listener stops in the background and restarts in the foreground; the foreground sync runs
    /// through `refreshAll()`.
    public func didEnterBackground() {
        kitManager.stellarKit?.stopListener()
    }

    public func willEnterForeground() {
        kitManager.stellarKit?.startListener()
    }

    /// The kit's data is not cleared for removed accounts, as before the plugin.
    public func clear(exceptAccountIds _: [String]) throws {}
}

extension StellarPlugin: SigningCapability {
    public func publicKeyRequests(account: Account) -> [PublicKeyRequest] {
        StellarKeyRefs.key(accountType: account.type).map { [PublicKeyRequest(key: $0, kind: .publicKey)] } ?? []
    }
}
