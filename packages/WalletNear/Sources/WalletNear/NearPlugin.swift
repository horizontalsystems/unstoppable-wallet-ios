import Combine
import Foundation
import MarketKit
import WalletCore

/// NEAR and its NEP-141 tokens. Its chain-specific configuration (the FastNEAR API key) comes through the initializer.
public final class NearPlugin: BlockchainPlugin, SendCapability, RestoreSettingsCapability {
    private struct State {
        let context: PluginContext
        let nodeManager: NearNodeManager
        let kitManager: NearKitManager
    }

    public let id = "near"
    public let descriptors = [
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
            sendToSelfAllowed: false,
            flags: [.singleTransactionSource, .transactionContactFilter, .phishingCheck]
        ),
    ]

    // Handler lists are constants, independent of `bootstrap` (tests read them unbootstrapped); `Core.init` reads them after it.
    public let sendHandlers: [SendHandler.Type] = [NearSendHandler.self]
    public let preSendHandlers: [PreSendHandler.Type] = [NearPreSendHandler.self]
    /// None: the account picker handler is the host's (`RestoreSettingsUI`); the capability stays for `restoreSettingTypes`.
    public let restoreSettingsHandlers: [RestoreSettingsHandler.Type] = []
    public let nodeNetworkHandlers: [NodeNetworkHandlerProvider.Type] = [NearNodeNetworkHandler.self]
    public let swapBroadcasters: [ISwapBroadcasterType.Type] = [NearSwapBroadcaster.self]

    private var state: State?

    /// The FastNEAR API key the kit and the account search service send; nil when the app has none.
    let fastNearApiKey: String?

    public init(fastNearApiKey: String?) {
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

    public func bootstrap(context: PluginContext) throws {
        let nodeManager = NearNodeManager(blockchainSettingsStorage: context.blockchainSettingsStorage)
        let kitManager = NearKitManager(
            restoreStateManager: context.restoreStateManager, restoreSettingsManager: context.restoreSettingsManager, marketKit: context.marketKit, walletManager: context.walletManager,
            nodeManager: nodeManager, testNetManager: context.testNetManager, appLabel: context.appLabel,
            fastNearApiKey: fastNearApiKey, autoEnableTokensOnReceive: context.autoEnableTokensOnReceive,
            signingKeyProvider: { [context] in try context.signingKey(account: $0, key: $1, blockchainType: .near) }
        )

        state = State(context: context, nodeManager: nodeManager, kitManager: kitManager)
    }
}

extension NearPlugin {
    /// For the static handler factories of this package, which run after launch.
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
    public func adapter(wallet: Wallet) -> IAdapter? {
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

    public func transactionsAdapter(source: TransactionSource, walletAdapter _: IAdapter) -> ITransactionsAdapter? {
        let state = bootstrapped
        let query = TokenQuery(blockchainType: .near, tokenType: .native)

        if let nearKit = state.kitManager.nearKit, let baseToken = try? state.context.coinManager.token(query: query) {
            return NearTransactionAdapter(nearKit: nearKit, source: source, baseToken: baseToken, coinManager: state.context.coinManager, spamWrapper: state.context.spamWrapper)
        }

        return nil
    }

    public var adaptersInvalidated: AnyPublisher<BlockchainType, Never> {
        kitManager.kitStoppedPublisher
            .map { _ in BlockchainType.near }
            .receive(on: DispatchQueue.global(qos: .userInitiated))
            .eraseToAnyPublisher()
    }
}

extension NearPlugin: LifecycleCapability {
    public func didEnterBackground() {
        kitManager.nearKit?.pause()
    }

    public func willEnterForeground() {
        kitManager.nearKit?.resume()
        kitManager.nearKit?.refresh()
    }

    public func clear(exceptAccountIds: [String]) throws {
        try NearAdapter.clear(except: exceptAccountIds)
    }
}

extension NearPlugin: SigningCapability {
    public func publicKeyRequests(account: Account) -> [PublicKeyRequest] {
        NearKeyRefs.key(accountType: account.type).map { [PublicKeyRequest(key: $0, kind: .publicKey)] } ?? []
    }
}
