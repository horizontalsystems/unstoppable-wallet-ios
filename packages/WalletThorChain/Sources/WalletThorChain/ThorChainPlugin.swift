import Combine
import Foundation
import MarketKit
import RxSwift
import ThorChainKit
import WalletCore

/// THORChain and Maya: two thornode networks served by one kit, each with its own endpoint manager and kit manager.
public final class ThorChainPlugin: BlockchainPlugin, SendCapability {
    private struct State {
        let context: PluginContext
        let thorChainEndpointManager: ThorChainEndpointManager
        let mayaChainEndpointManager: ThorChainEndpointManager
        let thorChainKitManager: ThorChainKitManager
        let mayaChainKitManager: ThorChainKitManager
        let adaptersInvalidatedSubject: PassthroughSubject<BlockchainType, Never>
        let endpointUpdatedSubject: PassthroughSubject<Void, Never>
        let disposeBag: DisposeBag
    }

    public let id = "thorchain"
    /// A THORChain or Maya memo is plainly readable on-chain
    public let descriptors = [
        BlockchainDescriptor(
            type: .thorChain,
            family: "thorchain",
            order: 8,
            memo: MemoPolicy(type: .onChainPublic, maxBytes: 250, ridesOpReturn: false),
            description: "RUNE, THORChain assets"
        ),
        BlockchainDescriptor(
            type: .mayaChain,
            family: "thorchain",
            order: 9,
            memo: MemoPolicy(type: .onChainPublic, maxBytes: 250, ridesOpReturn: false),
            description: "CACAO"
        ),
    ]

    // Handler lists are constants, independent of `bootstrap` (tests read them unbootstrapped); `Core.init` reads them after it.
    public let sendHandlers: [SendHandler.Type] = [ThorChainSendHandler.self]
    public let preSendHandlers: [PreSendHandler.Type] = [ThorChainPreSendHandler.self]
    public let swapBroadcasters: [ISwapBroadcasterType.Type] = [ThorChainSwapBroadcaster.self]
    public let nodeNetworkHandlers: [NodeNetworkHandlerProvider.Type] = []

    private var state: State?

    public init() {}

    private var bootstrapped: State {
        guard let state else {
            preconditionFailure("ThorChainPlugin is not bootstrapped")
        }
        return state
    }

    var adapterManager: AdapterManager {
        bootstrapped.context.adapterManager
    }

    var coinManager: CoinManager {
        bootstrapped.context.coinManager
    }

    var thorChainEndpointManager: ThorChainEndpointManager {
        bootstrapped.thorChainEndpointManager
    }

    var mayaChainEndpointManager: ThorChainEndpointManager {
        bootstrapped.mayaChainEndpointManager
    }

    var endpointUpdatedPublisher: AnyPublisher<Void, Never> {
        bootstrapped.endpointUpdatedSubject.eraseToAnyPublisher()
    }

    /// THORChain (RUNE) and Maya (CACAO) share the kit; each has its own endpoint manager.
    func endpointManager(blockchainType: BlockchainType) -> ThorChainEndpointManager {
        blockchainType == .mayaChain ? mayaChainEndpointManager : thorChainEndpointManager
    }

    /// THORChain (RUNE) and Maya (CACAO) share the kit; each has its own kit manager.
    func kitManager(blockchainType: BlockchainType) -> ThorChainKitManager {
        blockchainType == .mayaChain ? bootstrapped.mayaChainKitManager : bootstrapped.thorChainKitManager
    }

    public func bootstrap(context: PluginContext) throws {
        let thorChainEndpointManager = ThorChainEndpointManager(
            blockchainSettingsStorage: context.blockchainSettingsStorage,
            endpointProvider: ThorChainEndpointConfigurationProvider()
        )
        let thorChainKitManager = ThorChainKitManager(
            endpointManager: thorChainEndpointManager,
            appLabel: context.appLabel,
            autoEnableTokensOnReceive: context.autoEnableTokensOnReceive,
            restoreStateManager: context.restoreStateManager,
            marketKit: context.marketKit,
            walletManager: context.walletManager
        )
        let mayaChainEndpointManager = ThorChainEndpointManager(
            blockchainSettingsStorage: context.blockchainSettingsStorage,
            endpointProvider: MayaChainEndpointConfigurationProvider(),
            blockchainType: .mayaChain
        )
        // No auto-enable deps for Maya: the catalog has no Maya denoms and the app maps
        // .thorChainAsset to THOR only (ThorChainPlugin.supports(accountType:token:), ThorChainPlugin.adapter(wallet:)).
        let mayaChainKitManager = ThorChainKitManager(endpointManager: mayaChainEndpointManager, appLabel: context.appLabel, network: .mayaMainnet)

        let disposeBag = DisposeBag()
        let adaptersInvalidatedSubject = PassthroughSubject<BlockchainType, Never>()
        let endpointUpdatedSubject = PassthroughSubject<Void, Never>()

        // The subject is sent to on the scheduler's own background queue, one event after another (`observeOn` delivers
        // in order): never on a kit manager's queue, never from two threads at once
        Observable.merge(
            thorChainKitManager.kitUpdatedObservable.map { BlockchainType.thorChain },
            mayaChainKitManager.kitUpdatedObservable.map { BlockchainType.mayaChain }
        )
        .observeOn(ConcurrentDispatchQueueScheduler(qos: .userInitiated))
        .subscribe(onNext: { adaptersInvalidatedSubject.send($0) })
        .disposed(by: disposeBag)
        Observable.merge(thorChainEndpointManager.endpointObservable, mayaChainEndpointManager.endpointObservable)
            .subscribe(onNext: { endpointUpdatedSubject.send() })
            .disposed(by: disposeBag)

        state = State(
            context: context,
            thorChainEndpointManager: thorChainEndpointManager,
            mayaChainEndpointManager: mayaChainEndpointManager,
            thorChainKitManager: thorChainKitManager,
            mayaChainKitManager: mayaChainKitManager,
            adaptersInvalidatedSubject: adaptersInvalidatedSubject,
            endpointUpdatedSubject: endpointUpdatedSubject,
            disposeBag: disposeBag
        )
    }
}

extension ThorChainPlugin {
    /// For the static handler factories of this package, which run after launch.
    /// The one place of the THORChain code that reads the shared `Core`: the static factories (`SendHandler.instance(sendData:)`
    /// and its siblings) are class methods with no injection point.
    static var shared: ThorChainPlugin {
        guard let plugin = Core.shared.registry.plugin(ThorChainPlugin.self) else {
            preconditionFailure("ThorChainPlugin is not registered")
        }
        return plugin
    }
}

extension ThorChainPlugin: AdapterCapability {
    /// RUNE and THORChain assets on THORChain, CACAO on Maya.
    public func adapter(wallet: Wallet) -> IAdapter? {
        let blockchainType = wallet.token.blockchainType
        guard blockchainType == .thorChain || blockchainType == .mayaChain else { return nil }

        let denom: ThorChainKit.Denom
        switch wallet.token.type {
        case .native: denom = blockchainType == .mayaChain ? .cacao : .rune
        // Never fall back to the native coin on a malformed reference — that would move the wrong asset.
        case let .thorChainAsset(rawDenom):
            guard blockchainType == .thorChain, let parsed = try? ThorChainKit.Denom(rawValue: rawDenom) else { return nil }
            denom = parsed
        default: return nil
        }

        do {
            // Every denom of an account shares one kit; the wrapper is cached per account
            let wrapper = try kitManager(blockchainType: blockchainType).thorChainKitWrapper(account: wallet.account)
            return try ThorChainAdapter(thorChainKitWrapper: wrapper, denom: denom)
        } catch {
            return nil
        }
    }

    /// The transactions of the account's kit, through the app's transactions adapter decorators.
    public func transactionsAdapter(source: TransactionSource, walletAdapter _: IAdapter) -> ITransactionsAdapter? {
        let blockchainType = source.blockchainType
        let query = TokenQuery(blockchainType: blockchainType, tokenType: .native)

        if let thorChainKitWrapper = kitManager(blockchainType: blockchainType).thorChainKitWrapper,
           let baseToken = try? coinManager.token(query: query)
        {
            let adapter = ThorChainTransactionsAdapter(
                thorChainKitWrapper: thorChainKitWrapper,
                source: source,
                baseToken: baseToken,
                coinManager: coinManager
            )
            return TransactionsAdapterDecoratorFactory.decorate(adapter: adapter, source: source)
        }

        return nil
    }

    /// A new endpoint selection drops the network's kit, which recreates the network's adapters.
    public var adaptersInvalidated: AnyPublisher<BlockchainType, Never> {
        bootstrapped.adaptersInvalidatedSubject.eraseToAnyPublisher()
    }
}
