import Combine
import HsToolKit
import MarketKit
import WalletCore

/// Bitcoin, Bitcoin Cash, eCash, Litecoin and Dash.
public final class BitcoinPlugin: BlockchainPlugin, SendCapability {
    private struct State {
        let context: PluginContext
        let blockchainManager: BtcBlockchainManager
        let feeRateProviderFactory: FeeRateProviderFactory
        let kitKeysProvider: BitcoinKitKeysProvider
    }

    public let id = BlockchainDescriptor.bitcoinFamily
    public let descriptors = BitcoinPlugin.familyDescriptors

    // Handler lists are constants, independent of `bootstrap` (tests read them unbootstrapped); `Core.init` reads them after it.
    public let sendHandlers: [SendHandler.Type] = [BitcoinResendHandler.self, BitcoinSendHandler.self]
    public let preSendHandlers: [PreSendHandler.Type] = [BitcoinPreSendHandler.self]
    public let transactionServices: [TransactionService.Type] = [BitcoinResendTransactionService.self, UtxoTransactionService.self]
    public let swapBroadcasters: [ISwapBroadcasterType.Type] = [UtxoSwapBroadcaster.self]
    public let openCryptoPayBroadcasters: [IOpenCryptoPayBroadcasterType.Type] = [BitcoinHexBroadcaster.self]
    public let nodeNetworkHandlers: [NodeNetworkHandlerProvider.Type] = []

    private var state: State?

    public init() {}

    private var bootstrapped: State {
        guard let state else {
            preconditionFailure("BitcoinPlugin is not bootstrapped")
        }
        return state
    }

    var blockchainManager: BtcBlockchainManager {
        bootstrapped.blockchainManager
    }

    var feeRateProviderFactory: FeeRateProviderFactory {
        bootstrapped.feeRateProviderFactory
    }

    var kitKeysProvider: BitcoinKitKeysProvider {
        bootstrapped.kitKeysProvider
    }

    var adapterManager: AdapterManager {
        bootstrapped.context.adapterManager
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

    public func bootstrap(context: PluginContext) throws {
        state = State(
            context: context,
            blockchainManager: BtcBlockchainManager(marketKit: context.marketKit, storage: context.blockchainSettingsStorage),
            feeRateProviderFactory: FeeRateProviderFactory(),
            kitKeysProvider: BitcoinKitKeysProvider(context: context)
        )
    }
}

extension BitcoinPlugin {
    /// For the static handler factories of this package and the adapters, which run after launch.
    /// The one place of the Bitcoin code that reads the shared `Core`: the static factories (`SendHandler.instance(sendData:)`
    /// and its siblings) are class methods with no injection point.
    static var shared: BitcoinPlugin {
        guard let plugin = Core.shared.registry.plugin(BitcoinPlugin.self) else {
            preconditionFailure("BitcoinPlugin is not registered")
        }
        return plugin
    }
}

extension BitcoinPlugin: AdapterCapability {
    public func adapter(wallet: Wallet) -> IAdapter? {
        let blockchainType = wallet.token.blockchainType
        let syncMode = blockchainManager.syncMode(blockchainType: blockchainType, accountOrigin: wallet.account.origin)

        switch (wallet.token.type, blockchainType) {
        case (.derived, .bitcoin): return try? BitcoinAdapter(wallet: wallet, syncMode: syncMode)
        case (.addressType, .bitcoinCash): return try? BitcoinCashAdapter(wallet: wallet, syncMode: syncMode)
        case (.native, .ecash): return try? ECashAdapter(wallet: wallet, syncMode: syncMode)
        case (.derived, .litecoin): return try? LitecoinAdapter(wallet: wallet, syncMode: syncMode)
        case (.native, .dash): return try? DashAdapter(wallet: wallet, syncMode: syncMode)
        default: return nil
        }
    }

    /// The adapter serves its own transactions.
    public func transactionsAdapter(source _: TransactionSource, walletAdapter: IAdapter) -> ITransactionsAdapter? {
        walletAdapter as? ITransactionsAdapter
    }

    /// A change of a blockchain's restore source recreates its adapters, except those `recreatesAdapter(wallet:)` keeps.
    public var adaptersInvalidated: AnyPublisher<BlockchainType, Never> {
        blockchainManager.restoreModeUpdatedPublisher
    }

    /// A created wallet always syncs in the fastest mode, so the restore source does not concern it.
    public func recreatesAdapter(wallet: Wallet) -> Bool {
        wallet.account.origin == .restored
    }
}

extension BitcoinPlugin: LifecycleCapability {
    public func didEnterBackground() {}

    public func willEnterForeground() {}

    /// Each kit is cleared on its own, so a failure of one does not keep the data of the others. eCash is not cleared.
    public func clear(exceptAccountIds: [String]) throws {
        try? BitcoinAdapter.clear(except: exceptAccountIds)
        try? LitecoinAdapter.clear(except: exceptAccountIds)
        try? BitcoinCashAdapter.clear(except: exceptAccountIds)
        try? DashAdapter.clear(except: exceptAccountIds)
    }
}

private extension BitcoinPlugin {
    /// The derivations and address types a mnemonic restores; the default is the one a new wallet gets.
    static func derivedQueries(_ type: BlockchainType) -> (native: [TokenQuery], defaultQuery: TokenQuery) {
        (
            TokenType.Derivation.allCases.map { TokenQuery(blockchainType: type, tokenType: .derived(derivation: $0)) },
            TokenQuery(blockchainType: type, tokenType: .derived(derivation: MnemonicDerivation.default.derivation))
        )
    }

    /// A memo becomes an OP_RETURN output, broadcast in the clear (BitcoinCore OutputSetter): 80 bytes of data
    /// on Bitcoin, Litecoin and Dash, 220 on Bitcoin Cash and eCash.
    static let familyDescriptors: [BlockchainDescriptor] = {
        let family = BlockchainDescriptor.bitcoinFamily
        let bitcoinQueries = derivedQueries(.bitcoin)
        let litecoinQueries = derivedQueries(.litecoin)

        return [
            BlockchainDescriptor(
                type: .bitcoin,
                family: family,
                order: 0,
                nativeTokenQueries: bitcoinQueries.native,
                defaultTokenQuery: bitcoinQueries.defaultQuery,
                memo: MemoPolicy(type: .onChainPublic, maxBytes: 80, ridesOpReturn: true),
                uriScheme: "bitcoin",
                feePriceScale: .satoshi,
                blockTime: 600,
                description: "BTC (BIP44, BIP49, BIP84, BIP86)",
                removesUriScheme: true,
                flags: [.appStatusVisible]
            ),
            // BCH and eCash keep the scheme prefix as part of the canonical address form
            BlockchainDescriptor(
                type: .bitcoinCash,
                family: family,
                order: 19,
                nativeTokenQueries: TokenType.AddressType.allCases.map {
                    TokenQuery(blockchainType: .bitcoinCash, tokenType: .addressType(type: $0))
                },
                defaultTokenQuery: TokenQuery(blockchainType: .bitcoinCash, tokenType: .addressType(type: BitcoinCashCoinType.default.addressType)),
                memo: MemoPolicy(type: .onChainPublic, maxBytes: 220, ridesOpReturn: true),
                uriScheme: "bitcoincash",
                feePriceScale: .satoshi,
                blockTime: 600,
                description: "BCH (Legacy, CashAddress)",
                removesUriScheme: false,
                flags: [.appStatusVisible]
            ),
            BlockchainDescriptor(
                type: .ecash,
                family: family,
                order: 22,
                memo: MemoPolicy(type: .onChainPublic, maxBytes: 220, ridesOpReturn: true),
                uriScheme: "ecash",
                feePriceScale: .satoshi,
                blockTime: 600,
                description: "XEC",
                removesUriScheme: false,
                flags: [.appStatusVisible]
            ),
            BlockchainDescriptor(
                type: .litecoin,
                family: family,
                order: 18,
                nativeTokenQueries: litecoinQueries.native,
                defaultTokenQuery: litecoinQueries.defaultQuery,
                memo: MemoPolicy(type: .onChainPublic, maxBytes: 80, ridesOpReturn: true),
                uriScheme: "litecoin",
                feePriceScale: .satoshi,
                blockTime: 150,
                description: "LTC (BIP44, BIP49, BIP84, BIP86)",
                removesUriScheme: true,
                flags: [.appStatusVisible]
            ),
            BlockchainDescriptor(
                type: .dash,
                family: family,
                order: 17,
                memo: MemoPolicy(type: .onChainPublic, maxBytes: 80, ridesOpReturn: true),
                uriScheme: "dash",
                feePriceScale: .satoshi,
                blockTime: 150,
                description: "DASH",
                removesUriScheme: true,
                flags: [.appStatusVisible]
            ),
        ]
    }()
}
