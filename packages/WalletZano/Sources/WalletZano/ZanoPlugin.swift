import Combine
import HsToolKit
import MarketKit
import WalletCore
import ZanoKit

/// Zano and its confidential assets.
public final class ZanoPlugin: BlockchainPlugin, SendCapability {
    private struct State {
        let context: PluginContext
        let nodeManager: ZanoNodeManager
        let kitManager: ZanoKitManager
    }

    public let id = "zano"
    public let descriptors = [
        BlockchainDescriptor(
            type: .zano,
            family: "zano",
            order: 4,
            restoreSettingTypes: [.birthdayHeight],
            // ZanoKit passes the memo as the transfer's comment, encrypted on-chain
            memo: MemoPolicy(type: .onChainPrivate, maxBytes: 120, ridesOpReturn: false),
            uriScheme: "zano",
            blockTime: 60,
            description: "ZANO, confidential assets",
            removesUriScheme: true,
            flags: [.swapPrivateSendExcluded]
        ),
    ]

    // Handler lists are constants, independent of `bootstrap` (tests read them unbootstrapped); `Core.init` reads them after it.
    public let sendHandlers: [SendHandler.Type] = [ZanoSendHandler.self]
    public let preSendHandlers: [PreSendHandler.Type] = [ZanoPreSendHandler.self]
    public let swapBroadcasters: [ISwapBroadcasterType.Type] = [ZanoSwapBroadcaster.self]
    public let openCryptoPayBroadcasters: [IOpenCryptoPayBroadcasterType.Type] = [ZanoHashBroadcaster.self]
    public let restoreSettingsHandlers: [RestoreSettingsHandler.Type] = []
    public let nodeNetworkHandlers: [NodeNetworkHandlerProvider.Type] = []

    private var state: State?
    private let adapterInitRetry = AdapterInitRetry()

    public init() {}

    private var bootstrapped: State {
        guard let state else {
            preconditionFailure("ZanoPlugin is not bootstrapped")
        }
        return state
    }

    var nodeManager: ZanoNodeManager {
        bootstrapped.nodeManager
    }

    var kitManager: ZanoKitManager {
        bootstrapped.kitManager
    }

    var adapterManager: AdapterManager {
        bootstrapped.context.adapterManager
    }

    var coinManager: CoinManager {
        bootstrapped.context.coinManager
    }

    var networkManager: NetworkManager {
        bootstrapped.context.networkManager
    }

    var restoreSettingsManager: RestoreSettingsManager {
        bootstrapped.context.restoreSettingsManager
    }

    var logger: Logger {
        bootstrapped.context.logger
    }

    public func bootstrap(context: PluginContext) throws {
        let nodeStorage = ZanoNodeStorage(dbPool: context.dbPool)
        let nodeManager = ZanoNodeManager(blockchainSettingsStorage: context.blockchainSettingsStorage, zanoNodeStorage: nodeStorage)
        let kitManager = ZanoKitManager(
            restoreSettingsManager: context.restoreSettingsManager, walletManager: context.walletManager, zanoNodeManager: nodeManager,
            appLabel: context.appLabel, autoEnableTokensOnReceive: context.autoEnableTokensOnReceive, logger: context.logger,
            reachabilityManager: context.reachabilityManager
        )

        state = State(context: context, nodeManager: nodeManager, kitManager: kitManager)
    }
}

extension ZanoPlugin {
    /// For the static handler factories of this package, which run after launch.
    /// The one place of the Zano code that reads the shared `Core`: the static factories (`SendHandler.instance(sendData:)`
    /// and its siblings) are class methods with no injection point.
    static var shared: ZanoPlugin {
        guard let plugin = Core.shared.registry.plugin(ZanoPlugin.self) else {
            preconditionFailure("ZanoPlugin is not registered")
        }
        return plugin
    }
}

extension ZanoPlugin: AdapterCapability {
    public func adapter(wallet: Wallet) -> IAdapter? {
        switch wallet.token.type {
        case .native:
            if let kit = kit(wallet: wallet) {
                return ZanoAdapter(kit: kit, wallet: wallet, zanoKitManager: kitManager)
            }

        case let .zanoAsset(assetId):
            if let kit = kit(wallet: wallet),
               let baseToken = try? coinManager.token(query: .init(blockchainType: .zano, tokenType: .native))
            {
                return ZanoAdapter(
                    kit: kit,
                    assetId: assetId,
                    token: wallet.token,
                    baseToken: baseToken,
                    transactionSource: wallet.transactionSource,
                    zanoKitManager: kitManager
                )
            }

        default: ()
        }

        return nil
    }

    /// The shared kit of the wallet's account. When it cannot be created the wallet keeps its cached balance and
    /// shows syncing; its adapters are created again after a delay, or on refresh.
    private func kit(wallet: Wallet) -> ZanoKit.Kit? {
        do {
            let kit = try kitManager.kit(account: wallet.account)
            adapterInitRetry.didSucceed(accountId: wallet.account.id)
            return kit
        } catch AdapterError.unsupportedAccount {
            return nil
        } catch ZanoKitManager.KitManagerError.nodeChanged {
            // Not a failure: the node change queued a recreation in AdapterManager, which always ends in an adapter
            // pass that creates this one.
            logger.log(level: .debug, message: "Zano adapter: kit not created, the node changed", context: ["Zano"], save: false)
            return nil
        } catch {
            logger.log(level: .error, message: "Zano adapter: kit not created: \(SanitizedErrorDescription.description(of: error))", context: ["Zano"], save: true)
            adapterInitRetry.didFail(accountId: wallet.account.id) { [adapterManager] in
                adapterManager.initMissingAdapters()
            }
            return nil
        }
    }

    /// Each Zano adapter serves its own transactions.
    public func transactionsAdapter(source _: TransactionSource, walletAdapter: IAdapter) -> ITransactionsAdapter? {
        walletAdapter as? ITransactionsAdapter
    }

    /// A change of the selected node, or the removal of the selected custom node, recreates the kit and its adapters.
    public var adaptersInvalidated: AnyPublisher<BlockchainType, Never> {
        nodeManager.nodePublisher
    }

    /// With no kit after a failed creation, the adapters are created again.
    public func refreshAll() {
        if let kit = kitManager.kit {
            kit.refresh()
        } else if adapterInitRetry.restartForRefresh() {
            adapterManager.initMissingAdapters()
        }
    }

    /// The adapters share one kit, which restarts. With no kit after a failed creation, the adapters are created
    /// again.
    public func refresh(wallet _: Wallet, adapter _: IAdapter?) {
        if let kit = kitManager.kit {
            kit.restart()
        } else if adapterInitRetry.restartForRefresh() {
            adapterManager.initMissingAdapters()
        }
    }

    /// The adapters are recreated over a new kit, built for the node selected now.
    public func prepareAdapterRecreation(blockchainType _: BlockchainType) {
        kitManager.recreateKit()
    }
}

extension ZanoPlugin: LifecycleCapability {
    /// The kit keeps its own connection across background and foreground; the foreground refresh runs through
    /// `refreshAll()`.
    public func didEnterBackground() {}

    public func willEnterForeground() {}

    /// Removes the kit's wallet data of every account not in `exceptAccountIds`.
    public func clear(exceptAccountIds: [String]) throws {
        try ZanoAdapter.clear(except: exceptAccountIds)
    }

    /// The kit's status, while a kit is open.
    public func statusBlocks() -> [StatusBlock] {
        guard let kit = kitManager.kit else {
            return []
        }

        return [StatusBlock(title: "Zano", statusInfo: kit.statusInfo)]
    }
}
