import Combine
import HsToolKit
import MarketKit
import SwiftUI
import WalletCore

/// Monero.
public final class MoneroPlugin: BlockchainPlugin, SendCapability {
    private struct State {
        let context: PluginContext
        let nodeManager: MoneroNodeManager
        let activeAccountStorage: MoneroActiveAccountStorage
    }

    public let id = "monero"
    public let descriptors = [
        BlockchainDescriptor(
            type: .monero,
            family: "monero",
            order: 2,
            restoreSettingTypes: [.birthdayHeight],
            // MoneroKit stores the memo as a local user note on this device's wallet cache; nothing is broadcast
            memo: MemoPolicy(type: .local, maxBytes: 120, ridesOpReturn: false),
            uriScheme: "monero",
            blockTime: 120,
            description: "XMR",
            removesUriScheme: true,
            flags: [.swapPrivateSendExcluded, .appStatusVisible],
            uriAmountParameter: "tx_amount"
        ),
    ]

    // Handler lists are constants, independent of `bootstrap` (tests read them unbootstrapped); `Core.init` reads them after it.
    public let sendHandlers: [SendHandler.Type] = [MoneroSendHandler.self]
    public let preSendHandlers: [PreSendHandler.Type] = [MoneroPreSendHandler.self]
    public let transactionServices: [TransactionService.Type] = [MoneroTransactionService.self]
    public let swapBroadcasters: [ISwapBroadcasterType.Type] = [MoneroSwapBroadcaster.self]
    public let openCryptoPayBroadcasters: [IOpenCryptoPayBroadcasterType.Type] = [MoneroHashBroadcaster.self]
    public let restoreSettingsHandlers: [RestoreSettingsHandler.Type] = []
    public let nodeNetworkHandlers: [NodeNetworkHandlerProvider.Type] = []

    private var state: State?
    private let adapterInitRetry = AdapterInitRetry()

    public init() {}

    private var bootstrapped: State {
        guard let state else {
            preconditionFailure("MoneroPlugin is not bootstrapped")
        }
        return state
    }

    var nodeManager: MoneroNodeManager {
        bootstrapped.nodeManager
    }

    var activeAccountStorage: MoneroActiveAccountStorage {
        bootstrapped.activeAccountStorage
    }

    var adapterManager: AdapterManager {
        bootstrapped.context.adapterManager
    }

    var restoreSettingsManager: RestoreSettingsManager {
        bootstrapped.context.restoreSettingsManager
    }

    var accountManager: AccountManager {
        bootstrapped.context.accountManager
    }

    var currencyManager: CurrencyManager {
        bootstrapped.context.currencyManager
    }

    var marketKit: MarketKit.Kit {
        bootstrapped.context.marketKit
    }

    var logger: Logger {
        bootstrapped.context.logger
    }

    var reachabilityManager: ReachabilityManager {
        bootstrapped.context.reachabilityManager
    }

    var appLabel: String {
        bootstrapped.context.appLabel
    }

    public func bootstrap(context: PluginContext) throws {
        let nodeStorage = MoneroNodeStorage(dbPool: context.dbPool)
        let nodeManager = MoneroNodeManager(blockchainSettingsStorage: context.blockchainSettingsStorage, moneroNodeStorage: nodeStorage)
        let activeAccountStorage = MoneroActiveAccountStorage(userDefaultsStorage: context.userDefaultsStorage)

        state = State(context: context, nodeManager: nodeManager, activeAccountStorage: activeAccountStorage)
    }
}

public extension MoneroPlugin {
    /// The priority screen of a Monero send, for the fee data its send handler and swap quote give.
    func feeSettingsView(transactionService: ITransactionService, feeData: FeeData, feeToken: Token, currency: Currency, feeTokenRate: Decimal?) -> AnyView? {
        guard let service = transactionService as? MoneroTransactionService, let payload = feeData.moneroPayload else {
            return nil
        }

        return AnyView(
            MoneroFeeSettingsView(
                service: service,
                amount: payload.amount,
                address: payload.address,
                feeToken: feeToken,
                currency: currency,
                feeTokenRate: feeTokenRate
            )
        )
    }
}

extension MoneroPlugin {
    /// For the static handler factories and the views of this package, which run after launch.
    /// The one place of the Monero code that reads the shared `Core`: the static factories (`SendHandler.instance(sendData:)`
    /// and its siblings) are class methods with no injection point.
    static var shared: MoneroPlugin {
        guard let plugin = Core.shared.registry.plugin(MoneroPlugin.self) else {
            preconditionFailure("MoneroPlugin is not registered")
        }
        return plugin
    }
}

extension MoneroPlugin: AdapterCapability {
    /// Deferred while the startup auto-select resolves the fastest node, so the wallet never connects to a stale
    /// stored node; `didFinishLaunching()` creates it through `initMissingAdapters()` right after.
    public func adapter(wallet: Wallet) -> IAdapter? {
        guard wallet.token.type == .native else {
            return nil
        }

        let nodeManager = nodeManager

        guard !nodeManager.isResolvingFastestNode else {
            return nil
        }

        let restoreSettings = restoreSettingsManager.settings(accountId: wallet.account.id, blockchainType: .monero)
        let moneroNode = nodeManager.node(blockchainType: .monero)

        do {
            let adapter = try MoneroAdapter(
                wallet: wallet, restoreSettings: restoreSettings, node: moneroNode.node, activeAccountStorage: activeAccountStorage, logger: logger,
                reachabilityManager: reachabilityManager
            )
            adapterInitRetry.didSucceed(accountId: wallet.account.id)
            return adapter
        } catch AdapterError.unsupportedAccount {
            return nil
        } catch {
            // The wallet keeps its cached balance and shows syncing; the adapter is created again after a delay,
            // or on refresh.
            logger.log(level: .error, message: "Monero adapter: kit not created: \(SanitizedErrorDescription.description(of: error))", context: ["Monero"], save: true)
            adapterInitRetry.didFail(accountId: wallet.account.id) { [adapterManager] in
                adapterManager.initMissingAdapters()
            }
            return nil
        }
    }

    /// The Monero adapter serves its own transactions.
    public func transactionsAdapter(source _: TransactionSource, walletAdapter: IAdapter) -> ITransactionsAdapter? {
        walletAdapter as? ITransactionsAdapter
    }

    /// A change of the selected node, or the removal of the selected custom node, recreates the adapter.
    public var adaptersInvalidated: AnyPublisher<BlockchainType, Never> {
        nodeManager.nodePublisher
    }

    /// The adapter's kit restarts. With no adapter after a failed kit creation, the adapter is created again.
    public func refresh(wallet _: Wallet, adapter: IAdapter?) {
        if let adapter = adapter as? MoneroAdapter {
            adapter.restart()
        } else if adapterInitRetry.restartForRefresh() {
            adapterManager.initMissingAdapters()
        }
    }

    /// The adapter of `accountId` could not be created and no retry is left: only a refresh creates it again.
    func hasGivenUpAdapterCreation(accountId: String) -> Bool {
        adapterInitRetry.hasGivenUp(accountId: accountId)
    }

    /// A failed kit creation is retried with the refresh of all wallets; the existing adapters refresh themselves.
    public func refreshAll() {
        if adapterInitRetry.restartForRefresh() {
            adapterManager.initMissingAdapters()
        }
    }
}

extension MoneroPlugin: LifecycleCapability {
    /// The kit keeps its own connection across background and foreground.
    public func didEnterBackground() {}

    public func willEnterForeground() {}

    /// Removes the kit's wallet data of every account not in `exceptAccountIds`.
    public func clear(exceptAccountIds: [String]) throws {
        try MoneroAdapter.clear(except: exceptAccountIds)
    }

    /// While the startup auto-select resolves the fastest node, the adapters wait for it; they are created once it is
    /// resolved.
    public func didFinishLaunching() {
        let nodeManager = nodeManager

        if nodeManager.isResolvingFastestNode {
            Task { [nodeManager, adapterManager] in
                await nodeManager.autoSelectFastestNodeOnStartup()
                adapterManager.initMissingAdapters()
            }
        }
    }
}
