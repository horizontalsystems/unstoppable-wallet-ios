import Combine
import Foundation
import MarketKit

/// NEAR and its NEP-141 tokens. Its chain-specific configuration (the FastNEAR API key) comes through the initializer.
final class NearPlugin: BlockchainPlugin, SendCapability, RestoreSettingsCapability {
    private struct State {
        let context: PluginContext
        let nodeManager: NearNodeManager
        let kitManager: NearKitManager
    }

    let id = "near"
    let descriptors = [
        BlockchainDescriptor(
            type: .near,
            family: "near",
            order: 16,
            restoreSettingTypes: [.nearAccountId],
            // only a NEP-141 ft_transfer carries a memo; a NEAR transfer and a deposit have no field for it (Android memoDelivery = None)
            memo: MemoPolicy(type: .none, maxBytes: 256, ridesOpReturn: false),
            blockTime: 1,
            description: "NEAR, NEP-141 tokens",
            // Android NearAddressValidator refuses the account's own id as the receiver
            sendToSelfAllowed: false
        ),
    ]

    // Handler lists are constants: `HandlerRegistrations` reads them from an un-bootstrapped instance.
    let sendHandlers: [SendHandler.Type] = [NearSendHandler.self]
    let preSendHandlers: [PreSendHandler.Type] = [NearPreSendHandler.self]
    let restoreSettingsHandlers: [RestoreSettingsHandler.Type] = [NearAccountRestoreSettingsHandler.self]
    let nodeNetworkHandlers: [NodeNetworkHandlerProvider.Type] = [NearNodeNetworkHandler.self]
    let swapBroadcasters: [ISwapBroadcasterType.Type] = [NearSwapBroadcaster.self]

    private var state: State?

    /// The FastNEAR API key the kit and the account screens send; nil when the app has none.
    let fastNearApiKey: String?

    init(fastNearApiKey: String?) {
        self.fastNearApiKey = fastNearApiKey
    }

    private var bootstrapped: State {
        guard let state else {
            preconditionFailure("NearPlugin is not bootstrapped")
        }
        return state
    }

    var nodeManager: NearNodeManager {
        bootstrapped.nodeManager
    }

    var kitManager: NearKitManager {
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

    func bootstrap(context: PluginContext) throws {
        let nodeManager = NearNodeManager(blockchainSettingsStorage: context.blockchainSettingsStorage)
        let kitManager = NearKitManager(
            restoreStateManager: context.restoreStateManager, restoreSettingsManager: context.restoreSettingsManager, marketKit: context.marketKit, walletManager: context.walletManager,
            nodeManager: nodeManager, testNetManager: context.testNetManager, appLabel: context.appLabel,
            fastNearApiKey: fastNearApiKey, autoEnableTokensOnReceive: context.autoEnableTokensOnReceive
        )

        state = State(context: context, nodeManager: nodeManager, kitManager: kitManager)
    }
}

extension NearPlugin {
    /// For the static handler factories and screens of this folder, which run after launch. Not for generic code.
    /// The one place of the NEAR code that reads the shared `Core`: the static factories (`SendHandler.instance(sendData:)`
    /// and its siblings) are class methods with no injection point.
    static var shared: NearPlugin {
        guard let plugin = Core.shared.registry.plugin(NearPlugin.self) else {
            preconditionFailure("NearPlugin is not registered")
        }
        return plugin
    }
}

extension NearPlugin: AdapterCapability {
    func adapter(wallet: Wallet) -> IAdapter? {
        let kitManager = kitManager

        switch wallet.token.type {
        case .native:
            if let nearKit = try? kitManager.nearKit(account: wallet.account) {
                return NearAdapter(nearKit: nearKit)
            }

        case let .nep141(contractId):
            if let nearKit = try? kitManager.nearKit(account: wallet.account) {
                return NearTokenAdapter(nearKit: nearKit, nearKitManager: kitManager, token: wallet.token, contractId: contractId)
            }

        default: ()
        }

        return nil
    }

    func transactionsAdapter(source: TransactionSource, walletAdapter _: IAdapter) -> ITransactionsAdapter? {
        let state = bootstrapped
        let query = TokenQuery(blockchainType: .near, tokenType: .native)

        if let nearKit = state.kitManager.nearKit, let baseToken = try? state.context.coinManager.token(query: query) {
            return NearTransactionAdapter(nearKit: nearKit, source: source, baseToken: baseToken, coinManager: state.context.coinManager, spamWrapper: state.context.spamWrapper)
        }

        return nil
    }

    var adaptersInvalidated: AnyPublisher<BlockchainType, Never> {
        kitManager.kitStoppedPublisher
            .map { _ in BlockchainType.near }
            .receive(on: DispatchQueue.global(qos: .userInitiated))
            .eraseToAnyPublisher()
    }
}

extension NearPlugin: LifecycleCapability {
    func didEnterBackground() {
        kitManager.nearKit?.pause()
    }

    func willEnterForeground() {
        kitManager.nearKit?.resume()
        kitManager.nearKit?.refresh()
    }

    func clear(exceptAccountIds: [String]) throws {
        try NearAdapter.clear(except: exceptAccountIds)
    }
}
