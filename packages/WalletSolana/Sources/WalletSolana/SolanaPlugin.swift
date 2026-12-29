import Combine
import Foundation
import HsToolKit
import MarketKit
import WalletCore

/// Solana and its SPL tokens.
public final class SolanaPlugin: BlockchainPlugin, SendCapability {
    private struct State {
        let context: PluginContext
        let kitManager: SolanaKitManager
    }

    public let id = "solana"
    public let descriptors = [
        BlockchainDescriptor(
            type: .solana,
            family: "solana",
            order: 6,
            uriScheme: "solana",
            description: "SOL, SPL tokens",
            removesUriScheme: true
        ),
    ]

    // Handler lists are constants, independent of `bootstrap` (tests read them unbootstrapped); `Core.init` reads them after it.
    public let sendHandlers: [SendHandler.Type] = [SolanaSendHandler.self]
    public let preSendHandlers: [PreSendHandler.Type] = [SolanaPreSendHandler.self]
    public let swapBroadcasters: [ISwapBroadcasterType.Type] = [SolanaSwapBroadcaster.self]
    public let openCryptoPayBroadcasters: [IOpenCryptoPayBroadcasterType.Type] = [SolanaHashBroadcaster.self]

    private let alchemyApiKeys: [String]
    let jupiterApiKey: String?
    private var state: State?

    /// `alchemyApiKeys`: the Alchemy RPC keys; any non-empty list, even `[""]` (what the app passes when the
    /// Info.plist key is missing), puts the Alchemy source first, as before the plugin. Only `[]` leaves it out.
    /// `jupiterApiKey`: the Jupiter API key the Add Token screen reads SPL token info with; nil sends none.
    public init(alchemyApiKeys: [String], jupiterApiKey: String?) {
        self.alchemyApiKeys = alchemyApiKeys
        self.jupiterApiKey = jupiterApiKey
    }

    private var bootstrapped: State {
        guard let state else {
            preconditionFailure("SolanaPlugin is not bootstrapped")
        }
        return state
    }

    var kitManager: SolanaKitManager {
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

    var networkManager: NetworkManager {
        bootstrapped.context.networkManager
    }

    public func bootstrap(context: PluginContext) throws {
        let rpcSourceManager = SolanaRpcSourceManager(blockchainSettingsStorage: context.blockchainSettingsStorage, alchemyApiKeys: alchemyApiKeys)
        let kitManager = SolanaKitManager(
            rpcSourceManager: rpcSourceManager, restoreStateManager: context.restoreStateManager, marketKit: context.marketKit, walletManager: context.walletManager,
            appLabel: context.appLabel, autoEnableTokensOnReceive: context.autoEnableTokensOnReceive,
            signingKeyProvider: { [context] in try context.signingKey(account: $0, key: $1, blockchainType: .solana) }
        )

        state = State(context: context, kitManager: kitManager)
    }
}

extension SolanaPlugin {
    /// For the static handler factories of this package, which run after launch.
    /// The one place of the Solana code that reads the shared `Core`: the static factories (`SendHandler.instance(sendData:)`
    /// and its siblings) are class methods with no injection point.
    static var shared: SolanaPlugin {
        guard let plugin = Core.shared.registry.plugin(SolanaPlugin.self) else {
            preconditionFailure("SolanaPlugin is not registered")
        }
        return plugin
    }
}

extension SolanaPlugin: AdapterCapability {
    public func adapter(wallet: Wallet) -> IAdapter? {
        let kitManager = kitManager

        switch wallet.token.type {
        case .native:
            if let solanaKit = try? kitManager.solanaKit(account: wallet.account) {
                return SolanaAdapter(solanaKit: solanaKit)
            }

        case let .spl(mintAddress):
            if let solanaKit = try? kitManager.solanaKit(account: wallet.account) {
                return SplAdapter(solanaKit: solanaKit, mintAddress: mintAddress)
            }

        default: ()
        }

        return nil
    }

    public func transactionsAdapter(source: TransactionSource, walletAdapter _: IAdapter) -> ITransactionsAdapter? {
        let state = bootstrapped
        let query = TokenQuery(blockchainType: .solana, tokenType: .native)

        if let solanaKit = state.kitManager.solanaKit, let baseToken = try? state.context.coinManager.token(query: query) {
            return SolanaTransactionsAdapter(solanaKit: solanaKit, source: source, baseToken: baseToken, coinManager: state.context.coinManager, spamWrapper: state.context.spamWrapper)
        }

        return nil
    }

    /// Solana has no runtime RPC source switch, so its adapters are never invalidated.
    public var adaptersInvalidated: AnyPublisher<BlockchainType, Never> {
        Empty<BlockchainType, Never>().eraseToAnyPublisher()
    }

    public func refreshAll() {
        kitManager.solanaKit?.refresh()
    }

    /// The adapters refresh through the kit they share.
    public func refresh(wallet _: Wallet, adapter _: IAdapter?) {
        kitManager.solanaKit?.refresh()
    }
}

extension SolanaPlugin: LifecycleCapability {
    public func didEnterBackground() {
        kitManager.solanaKit?.pause()
    }

    public func willEnterForeground() {
        // the public key may not have been readable while the device was locked
        if kitManager.isWaitingForSigningKey {
            adapterManager.initMissingAdapters()
        }

        kitManager.solanaKit?.resume()
        kitManager.solanaKit?.refresh()
    }

    /// The kit's data is not cleared for removed accounts, as before the plugin.
    public func clear(exceptAccountIds _: [String]) throws {}
}

extension SolanaPlugin: PaymentCapability {}

extension SolanaPlugin: SigningCapability {
    public func publicKeyRequests(account: Account) -> [PublicKeyRequest] {
        SolanaKeyRefs.key(accountType: account.type).map { [PublicKeyRequest(key: $0, kind: .publicKey)] } ?? []
    }
}
