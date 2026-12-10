import Combine
import MarketKit
import WalletCore

/// TON and its jettons, with TonConnect.
public final class TonPlugin: BlockchainPlugin, SendCapability {
    private struct State {
        let context: PluginContext
        let kitManager: TonKitManager
        let tonConnectManager: TonConnectManager
    }

    public let id = "ton"
    public let descriptors = [
        BlockchainDescriptor(
            type: .ton,
            family: "ton",
            order: 21,
            // a TON comment, kept within one comment cell
            memo: MemoPolicy(type: .onChainPublic, maxBytes: 120, ridesOpReturn: false),
            uriScheme: "ton",
            blockTime: 5,
            description: "TON",
            removesUriScheme: true,
            flags: [.singleTransactionSource, .transactionContactFilter, .appStatusVisible]
        ),
    ]

    // Handler lists are constants, independent of `bootstrap` (tests read them unbootstrapped); `Core.init` reads them after it.
    public let sendHandlers: [SendHandler.Type] = [TonSendHandler.self, TonConnectSendHandler.self]
    public let preSendHandlers: [PreSendHandler.Type] = [TonPreSendHandler.self]
    public let swapBroadcasters: [ISwapBroadcasterType.Type] = [TonSwapBroadcaster.self]

    private var state: State?

    public init() {}

    private var bootstrapped: State {
        guard let state else {
            preconditionFailure("TonPlugin is not bootstrapped")
        }
        return state
    }

    var kitManager: TonKitManager {
        bootstrapped.kitManager
    }

    var tonConnectManager: TonConnectManager {
        bootstrapped.tonConnectManager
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

    public func bootstrap(context: PluginContext) throws {
        let kitManager = TonKitManager(
            restoreStateManager: context.restoreStateManager, walletManager: context.walletManager,
            appLabel: context.appLabel, autoEnableTokensOnReceive: context.autoEnableTokensOnReceive
        )

        // the stored TonConnect sessions and their bridge, as before the plugin; nothing opens them while TonConnect
        // has no entry point
        let tonConnectStorage = try TonConnectStorage(dbPool: context.dbPool)
        let tonConnectManager = TonConnectManager(storage: tonConnectStorage, accountManager: context.accountManager)

        state = State(context: context, kitManager: kitManager, tonConnectManager: tonConnectManager)
    }
}

extension TonPlugin {
    /// For the static handler factories and the views of this package, which run after launch.
    /// The one place of the TON code that reads the shared `Core`: the static factories (`SendHandler.instance(sendData:)`
    /// and its siblings) are class methods with no injection point.
    static var shared: TonPlugin {
        guard let plugin = Core.shared.registry.plugin(TonPlugin.self) else {
            preconditionFailure("TonPlugin is not registered")
        }
        return plugin
    }
}

extension TonPlugin: AdapterCapability {
    public func adapter(wallet: Wallet) -> IAdapter? {
        let kitManager = kitManager

        switch wallet.token.type {
        case .native:
            if let tonKit = try? kitManager.tonKit(account: wallet.account) {
                return TonAdapter(tonKit: tonKit)
            }

        case let .jetton(address):
            do {
                let tonKit = try kitManager.tonKit(account: wallet.account)
                return try JettonAdapter(tonKit: tonKit, address: address)
            } catch {}

        default: ()
        }

        return nil
    }

    public func transactionsAdapter(source: TransactionSource, walletAdapter _: IAdapter) -> ITransactionsAdapter? {
        let state = bootstrapped
        let query = TokenQuery(blockchainType: .ton, tokenType: .native)

        if let tonKit = state.kitManager.tonKit, let baseToken = try? state.context.coinManager.token(query: query) {
            return TonTransactionAdapter(tonKit: tonKit, source: source, baseToken: baseToken, coinManager: state.context.coinManager)
        }

        return nil
    }

    /// TON has no runtime source switch, so its adapters are never invalidated.
    public var adaptersInvalidated: AnyPublisher<BlockchainType, Never> {
        Empty<BlockchainType, Never>().eraseToAnyPublisher()
    }

    public func refreshAll() {
        kitManager.tonKit?.sync()
    }

    /// The adapters refresh through the kit they share.
    public func refresh(wallet _: Wallet, adapter _: IAdapter?) {
        kitManager.tonKit?.sync()
    }
}

extension TonPlugin: LifecycleCapability {
    /// The kit's live listener stops in the background and restarts in the foreground; the foreground sync runs
    /// through `refreshAll()`.
    public func didEnterBackground() {
        kitManager.tonKit?.stopListener()
    }

    public func willEnterForeground() {
        kitManager.tonKit?.startListener()
    }

    /// The kit's data is not cleared for removed accounts, as before the plugin.
    public func clear(exceptAccountIds _: [String]) throws {}
}
