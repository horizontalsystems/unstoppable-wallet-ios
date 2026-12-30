import Combine
import Foundation
import MarketKit
import WalletCore
import XrpKit

/// The XRP Ledger and its issued currencies.
public final class XrpPlugin: BlockchainPlugin, SendCapability {
    private struct State {
        let context: PluginContext
        let nodeManager: XrpNodeManager
        let kitManager: XrpKitManager
    }

    public let id = "xrp"
    public let descriptors = [
        BlockchainDescriptor(
            type: .xrp,
            family: "xrp",
            order: 15,
            // the send form offers no memo: the recipient-facing field is the Payment's DestinationTag
            memo: .none,
            // no standard exists (XLS-32 `xrpl:` is stagnant); this is the Android scheme
            uriScheme: "xrp",
            blockTime: 4,
            description: "XRP, XRPL tokens",
            // the ledger rejects a payment to the sending account itself (temREDUNDANT)
            sendToSelfAllowed: false,
            removesUriScheme: true,
            // the private send provider delivers no destination tag with the payout
            flags: [.singleTransactionSource, .transactionContactFilter, .phishingCheck, .privateSendUnsupported, .destinationTag],
            // the kit's default TrustSet limit stands for "no cap"
            unlimitedTokenValue: XrpKit.Kit.defaultTrustLimit
        ),
    ]

    // Handler lists are constants, independent of `bootstrap` (tests read them unbootstrapped); `Core.init` reads them after it.
    public let sendHandlers: [SendHandler.Type] = [XrpSendHandler.self]
    public let preSendHandlers: [PreSendHandler.Type] = [XrpPreSendHandler.self]
    public let nodeNetworkHandlers: [NodeNetworkHandlerProvider.Type] = [XrpNodeNetworkHandler.self]
    public let swapBroadcasters: [ISwapBroadcasterType.Type] = [XrpSwapBroadcaster.self]

    private var state: State?

    public init() {}

    private var bootstrapped: State {
        guard let state else {
            preconditionFailure("XrpPlugin is not bootstrapped")
        }
        return state
    }

    var nodeManager: XrpNodeManager {
        bootstrapped.nodeManager
    }

    var kitManager: XrpKitManager {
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
        let nodeManager = XrpNodeManager(blockchainSettingsStorage: context.blockchainSettingsStorage)
        let kitManager = XrpKitManager(
            restoreStateManager: context.restoreStateManager, marketKit: context.marketKit, walletManager: context.walletManager, nodeManager: nodeManager,
            testNetManager: context.testNetManager, appLabel: context.appLabel, autoEnableTokensOnReceive: context.autoEnableTokensOnReceive,
            signingKeyProvider: { [context] in try context.signingKey(account: $0, key: $1, blockchainType: .xrp) }
        )

        state = State(context: context, nodeManager: nodeManager, kitManager: kitManager)
    }
}

extension XrpPlugin {
    /// For the static handler factories and screens of this package, which run after launch.
    /// The one place of the XRP code that reads the shared `Core`: the static factories (`SendHandler.instance(sendData:)`
    /// and its siblings) are class methods with no injection point.
    static var shared: XrpPlugin {
        guard let plugin = Core.shared.registry.plugin(XrpPlugin.self) else {
            preconditionFailure("XrpPlugin is not registered")
        }
        return plugin
    }
}

extension XrpPlugin: AdapterCapability {
    public func adapter(wallet: Wallet) -> IAdapter? {
        let kitManager = kitManager

        switch wallet.token.type {
        case .native:
            if let xrpKit = try? kitManager.xrpKit(account: wallet.account) {
                return XrpAdapter(xrpKit: xrpKit)
            }

        case let .xrpAsset(currency, issuer):
            if let xrpKit = try? kitManager.xrpKit(account: wallet.account) {
                return XrpTokenAdapter(xrpKit: xrpKit, token: wallet.token, currency: currency, issuer: issuer)
            }

        default: ()
        }

        return nil
    }

    public func transactionsAdapter(source: TransactionSource, walletAdapter _: IAdapter) -> ITransactionsAdapter? {
        let state = bootstrapped
        let query = TokenQuery(blockchainType: .xrp, tokenType: .native)

        if let xrpKit = state.kitManager.xrpKit, let baseToken = try? state.context.coinManager.token(query: query) {
            return XrpTransactionAdapter(xrpKit: xrpKit, source: source, baseToken: baseToken, coinManager: state.context.coinManager, spamWrapper: state.context.spamWrapper)
        }

        return nil
    }

    public var adaptersInvalidated: AnyPublisher<BlockchainType, Never> {
        kitManager.kitStoppedPublisher
            .map { _ in BlockchainType.xrp }
            .receive(on: DispatchQueue.global(qos: .userInitiated))
            .eraseToAnyPublisher()
    }
}

extension XrpPlugin: LifecycleCapability {
    public func didEnterBackground() {
        kitManager.xrpKit?.pause()
    }

    public func willEnterForeground() {
        kitManager.xrpKit?.resume()
        kitManager.xrpKit?.refresh()
    }

    public func clear(exceptAccountIds: [String]) throws {
        try XrpAdapter.clear(except: exceptAccountIds)
    }
}

extension XrpPlugin: SigningCapability {
    public func publicKeyRequests(account: Account) -> [PublicKeyRequest] {
        XrpKeyRefs.key(accountType: account.type).map { [PublicKeyRequest(key: $0, kind: .publicKey)] } ?? []
    }
}
