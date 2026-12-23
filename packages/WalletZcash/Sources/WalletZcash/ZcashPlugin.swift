import Combine
import Foundation
import HsToolKit
import MarketKit
import WalletCore
import ZODLSwiftWalletSDK

/// Zcash.
public final class ZcashPlugin: BlockchainPlugin, SendCapability {
    private struct State {
        let context: PluginContext
        let nodeManager: ZcashNodeManager
        let endpointSwitcher: ZcashEndpointSwitcher
        let settings: ZcashSettingsStorage
    }

    /// Built on first use, after launch: they read the adapter manager and the app manager, which `bootstrap` must not.
    private struct NodeAutoSelection {
        let updateSignalProvider: ZcashNodeUpdateSignalProvider
        let autoSelector: NodeAutoSelector
    }

    public let id = "zcash"
    public let descriptors = [
        BlockchainDescriptor(
            type: .zcash,
            family: "zcash",
            order: 3,
            restoreSettingTypes: [.birthdayHeight],
            // shielded memos are encrypted to the recipient; transparent addresses carry no memo at all
            memo: MemoPolicy(type: .onChainPrivate, maxBytes: 512, ridesOpReturn: false),
            uriScheme: "zcash",
            blockTime: 75,
            description: "ZEC",
            // the native coin cannot be sent to the wallet's own address; other token types can
            sendToSelfAllowed: false,
            tokenSendToSelfAllowed: true,
            removesUriScheme: true,
            flags: [.transactionContactFilter, .swapPrivateSendExcluded, .appStatusVisible]
        ),
    ]

    // Handler lists are constants, independent of `bootstrap` (tests read them unbootstrapped); `Core.init` reads them after it.
    public let sendHandlers: [SendHandler.Type] = [ZcashSendHandler.self, ShieldSendHandler.self, MigrationSendHandler.self]
    public let preSendHandlers: [PreSendHandler.Type] = [ZcashPreSendHandler.self]
    public let transactionServices: [TransactionService.Type] = [ZcashTransactionService.self]
    public let spendStepHandlers: [SpendStepHandler.Type] = [ZcashShieldStepHandler.self]
    public let swapBroadcasters: [ISwapBroadcasterType.Type] = [ZcashSwapBroadcaster.self]
    public let nodeNetworkHandlers: [NodeNetworkHandlerProvider.Type] = [ZcashNodeNetworkHandler.self]
    public let restoreSettingsHandlers: [RestoreSettingsHandler.Type] = []

    private var state: State?

    private let nodeAutoSelectionLock = NSLock()
    private var _nodeAutoSelection: NodeAutoSelection?

    /// A constant, so the host can subscribe before `bootstrap`.
    private let uiRequestSubject = PassthroughSubject<ZcashUIRequest, Never>()

    public init() {}

    private var bootstrapped: State {
        guard let state else {
            preconditionFailure("ZcashPlugin is not bootstrapped")
        }
        return state
    }

    var nodeManager: ZcashNodeManager {
        bootstrapped.nodeManager
    }

    var endpointSwitcher: ZcashEndpointSwitcher {
        bootstrapped.endpointSwitcher
    }

    var settings: ZcashSettingsStorage {
        bootstrapped.settings
    }

    var adapterManager: AdapterManager {
        bootstrapped.context.adapterManager
    }

    var appManager: AppManager {
        bootstrapped.context.appManager
    }

    var backgroundTaskManager: BackgroundTaskManager {
        bootstrapped.context.backgroundTaskManager
    }

    var accountManager: AccountManager {
        bootstrapped.context.accountManager
    }

    var coinManager: CoinManager {
        bootstrapped.context.coinManager
    }

    var walletManager: WalletManager {
        bootstrapped.context.walletManager
    }

    var balanceHiddenManager: BalanceHiddenManager {
        bootstrapped.context.balanceHiddenManager
    }

    var restoreSettingsManager: RestoreSettingsManager {
        bootstrapped.context.restoreSettingsManager
    }

    var networkManager: NetworkManager {
        bootstrapped.context.networkManager
    }

    var logger: HsToolKit.Logger {
        bootstrapped.context.logger
    }

    var appLabel: String {
        bootstrapped.context.appLabel
    }

    var networkType: NetworkType {
        bootstrapped.context.testNetManager.testNetEnabled ? .testnet : .mainnet
    }

    /// The adapters of the active ZEC wallets.
    private var liveAdapters: [ZcashAdapter] {
        walletManager.activeWallets
            .filter { $0.token.blockchainType == .zcash }
            .compactMap { adapterManager.adapter(for: $0) as? ZcashAdapter }
    }

    /// The latest block height a live ZEC wallet knows. 0 when no Zcash adapter is live: the Sapling rule then
    /// refuses nothing (ZIP 219 is judged again by the send path once there is a tip).
    var lastBlockHeight: Int {
        liveAdapters.first?.lastBlockHeight ?? 0
    }

    private var nodeAutoSelection: NodeAutoSelection {
        nodeAutoSelectionLock.withLock {
            if let nodeAutoSelection = _nodeAutoSelection {
                return nodeAutoSelection
            }

            let context = bootstrapped.context
            let updateSignalProvider = ZcashNodeUpdateSignalProvider(adapterManager: context.adapterManager, appLabel: context.appLabel, appManager: context.appManager)
            let autoSelector = NodeAutoSelector(
                engine: ZcashNodeAutoSelectEngine(nodeManager: nodeManager, coinManager: context.coinManager, adapterManager: context.adapterManager),
                updateSignalProvider: updateSignalProvider,
                reachabilityManager: context.reachabilityManager
            )
            let nodeAutoSelection = NodeAutoSelection(updateSignalProvider: updateSignalProvider, autoSelector: autoSelector)
            _nodeAutoSelection = nodeAutoSelection
            return nodeAutoSelection
        }
    }

    public func bootstrap(context: PluginContext) throws {
        let settings = ZcashSettingsStorage(blockchainSettingsStorage: context.blockchainSettingsStorage, userDefaultsStorage: context.userDefaultsStorage)
        let nodeStorage = ZcashNodeStorage(dbPool: context.dbPool)
        let nodeManager = ZcashNodeManager(testNetManager: context.testNetManager, settingsStorage: settings, zcashNodeStorage: nodeStorage)
        let endpointSwitcher = ZcashEndpointSwitcher(nodeManager: nodeManager) { [weak self] in
            self?.liveAdapters ?? []
        }

        state = State(context: context, nodeManager: nodeManager, endpointSwitcher: endpointSwitcher, settings: settings)
    }
}

extension ZcashPlugin {
    /// For the static handler factories of this package, which run after launch.
    /// The one place of the Zcash code that reads the shared `Core`: the static factories (`SendHandler.instance(sendData:)`
    /// and its siblings) are class methods with no injection point.
    static var shared: ZcashPlugin {
        guard let plugin = registered else {
            preconditionFailure("ZcashPlugin is not registered")
        }
        return plugin
    }

    /// The registered plugin; nil without a `Core`, as in the package's tests.
    static var registered: ZcashPlugin? {
        Core.instance?.registry.plugin(ZcashPlugin.self)
    }
}

extension ZcashPlugin: AdapterCapability {
    public func adapter(wallet: Wallet) -> IAdapter? {
        guard wallet.token.type == .native else {
            return nil
        }

        // the stall signal attaches to the adapter data this adapter is published in
        _ = nodeAutoSelection

        let restoreSettings = restoreSettingsManager.settings(accountId: wallet.account.id, blockchainType: .zcash)
        let endpoint = ZcashAdapter.endpoint(url: nodeManager.node(blockchainType: .zcash).url)
        return try? ZcashAdapter(wallet: wallet, restoreSettings: restoreSettings, endpoint: endpoint)
    }

    public func transactionsAdapter(source _: TransactionSource, walletAdapter: IAdapter) -> ITransactionsAdapter? {
        walletAdapter as? ITransactionsAdapter
    }

    /// The endpoint changes in place (`ZcashEndpointSwitcher`), so an adapter is never recreated.
    public var adaptersInvalidated: AnyPublisher<BlockchainType, Never> {
        Empty().eraseToAnyPublisher()
    }
}

extension ZcashPlugin: LifecycleCapability {
    public func didEnterBackground() {}

    public func willEnterForeground() {}

    public func clear(exceptAccountIds: [String]) throws {
        try ZcashAdapter.clear(except: exceptAccountIds)
    }

    /// Fire-and-forget, no adapter deferral: the adapter starts on the stored node and the probe switches it in place
    /// only when a faster node wins. Gated on a ZEC wallet existing.
    public func didFinishLaunching() {
        let autoSelector = nodeAutoSelection.autoSelector

        if walletManager.activeWallets.contains(where: { $0.token.blockchainType == .zcash }) {
            Task {
                await autoSelector.autoSelectFastestNodeOnStartup()
            }
        }
    }
}

public extension ZcashPlugin {
    /// The screens the package asks the host to show (see `ZcashUIRequest`). Requests are not buffered: one sent while
    /// nobody listens is dropped.
    ///
    /// The host's `ZcashUI` drops a shielding or migration prompt whose `accountId` is no longer the active account. A
    /// shielding prompt counts as offered only once the host reports it handed over for presentation, so a dropped one,
    /// or one nobody heard, is offered again for the same balance after the wallet's next sync. The migration prompt is
    /// sent at most once per adapter, so a dropped one comes again with the wallet's next adapter (after switching back
    /// to the account, or a relaunch). The token page still offers shielding and migration through its rows.
    var uiRequests: AnyPublisher<ZcashUIRequest, Never> {
        uiRequestSubject.eraseToAnyPublisher()
    }
}

extension ZcashPlugin {
    /// Sends a request to the host's `ZcashUI`, from any thread.
    func request(_ request: ZcashUIRequest) {
        uiRequestSubject.send(request)
    }
}
