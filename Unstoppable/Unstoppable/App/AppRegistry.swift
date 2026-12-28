import Foundation
import MarketKit
import WalletBitcoin
import WalletCore
import WalletMonero
import WalletNear
import WalletSolana
import WalletStellar
import WalletThorChain
import WalletTon
import WalletXrp
import WalletZano
import WalletZcash

/// The one file of the app that names blockchain plugins and gives each its chain-specific configuration.
enum AppRegistry {
    /// The one Bitcoin-family plugin instance of the process, shared by `plugins()` and `chainUIs()` as `thorChain` is.
    private static let bitcoin = BitcoinPlugin()
    /// The one THORChain plugin instance of the process, created lazily on first use: `plugins()` and `chainUIs()` both
    /// use it, so `ThorChainUI` acts on the plugin `Core` bootstraps.
    private static let thorChain = ThorChainPlugin(runebondApiKey: infoPlistString(key: "RunebondApiKey"))
    /// The one XRP plugin instance of the process, shared by `plugins()` and `chainUIs()` as `thorChain` is.
    private static let xrp = XrpPlugin()
    /// The one Stellar plugin instance of the process, shared by `plugins()` and `chainUIs()` as `thorChain` is.
    private static let stellar = StellarPlugin()
    /// The one NEAR plugin instance of the process, shared by `plugins()` and `chainUIs()` as `thorChain` is.
    private static let near = NearPlugin(fastNearApiKey: infoPlistString(key: "FastNearApiKey"))
    /// The one Zano plugin instance of the process, shared by `plugins()` and `chainUIs()` as `thorChain` is.
    private static let zano = ZanoPlugin()
    /// The one Monero plugin instance of the process, shared by `plugins()` and `chainUIs()` as `thorChain` is.
    private static let monero = MoneroPlugin()
    /// The one Zcash plugin instance of the process, shared by `plugins()` and `chainUIs()` as `thorChain` is.
    private static let zcash = ZcashPlugin()

    /// In the order of `BlockchainType.supported`; each extracted family replaces its built-in entry in place.
    static func plugins() -> [BlockchainPlugin] {
        let builtIn = Dictionary(uniqueKeysWithValues: BuiltInPlugins.all().map { ($0.id, $0) })
        let ordered: [BlockchainPlugin?] = [
            bitcoin, zcash, monero, zano, builtIn[BlockchainDescriptor.evmFamily], builtIn["tron"],
            thorChain,
            TonPlugin(),
            stellar,
            xrp,
            near,
            SolanaPlugin(alchemyApiKeys: infoPlistList(key: "SolanaAlchemyApiKeys"), jupiterApiKey: infoPlistString(key: "JupiterApiKey")),
        ]
        let plugins = ordered.compactMap { $0 }

        assert(Set(builtIn.keys).isSubset(of: plugins.map(\.id)), "a built-in plugin is missing from AppRegistry.plugins()")

        return plugins
    }

    /// The product choices that name chains.
    static let productDefaults = ProductDefaults(
        newAccountTokenQueries: [
            TokenQuery(blockchainType: .bitcoin, tokenType: .derived(derivation: .bip84)),
            TokenQuery(blockchainType: .ethereum, tokenType: .native),
            TokenQuery(blockchainType: .zcash, tokenType: .native),
            TokenQuery(blockchainType: .monero, tokenType: .native),
        ],
        balanceConversionTokenQueries: [
            TokenQuery(blockchainType: .bitcoin, tokenType: .derived(derivation: .bip84)),
            TokenQuery(blockchainType: .ethereum, tokenType: .native),
        ],
        swapPopularTokens: ProductDefaults.SwapPopularTokens(
            nativeBlockchainTypes: [.bitcoin, .ethereum, .monero, .zcash, .tron],
            usdtCoinUids: [
                "tether",
                "polygon-bridged-usdt-polygon",
                "binance-bridged-usdt-bnb-smart-chain",
                "l2-standard-bridged-usdt-base",
                "arbitrum-bridged-usdt-arbitrum",
            ],
            usdcCoinUid: "usd-coin",
            primaryStableBlockchainType: .ethereum,
            tailStableBlockchainTypes: [.tron, .binanceSmartChain, .base]
        ),
        swapFallbackTokenInQuery: TokenQuery(blockchainType: .bitcoin, tokenType: .derived(derivation: .bip84)),
        swapFallbackTokenOutQuery: TokenQuery(blockchainType: .monero, tokenType: .native),
        swapNetworkPriority: [.ethereum, .tron, .binanceSmartChain],
        marketSearchBlockchainTypes: [
            .arbitrumOne,
            .avalanche,
            .base,
            .binanceSmartChain,
            .ethereum,
            .fantom,
            .gnosis,
            .unsupported(uid: "harmony"),
            .unsupported(uid: "huobi-token"),
            .unsupported(uid: "iotex"),
            .unsupported(uid: "moonriver"),
            .unsupported(uid: "okex-chain"),
            .optimism,
            .polygon,
            .unsupported(uid: "solana"),
            .unsupported(uid: "sora"),
            .stellar,
            .unsupported(uid: "tomochain"),
            .unsupported(uid: "xdai"),
            .zkSync,
            .robinhood,
            .arc,
        ],
        donationAddresses: [
            .bitcoin: "bc1qxt5u5swx3sk6y2923whr4tvjreza43g37czv67",
            .bitcoinCash: "bitcoincash:qz6sy9fq66yvfl5mvpfv3v2nqw5pervvkc425nj9g0\n",
            .ecash: "ecash:qp6t4rqd4qdlq0vlucjhucjxygn5969j3cdan6ykzr\n",
            .litecoin: "ltc1q05f90wt464h8dft9t7q9sp9n0qeprlv30070at\n",
            .dash: "Xp24AqFUP9nF3ycLCmTDvgezxSt3RAKP2r",
            .zcash: "zs1jpd8u7zghtq5eg48l384y6fpy7cr0xmqehnw5mujpm8v2u7jr9a3j7luftqpthf6a8f720vdfyn",
            .ethereum: "0xA24c159C7f1E4A04dab7c364C2A8b87b3dBa4cd1",
            .binanceSmartChain: "0xA24c159C7f1E4A04dab7c364C2A8b87b3dBa4cd1",
            .polygon: "0xA24c159C7f1E4A04dab7c364C2A8b87b3dBa4cd1",
            .avalanche: "0xA24c159C7f1E4A04dab7c364C2A8b87b3dBa4cd1",
            .optimism: "0xA24c159C7f1E4A04dab7c364C2A8b87b3dBa4cd1",
            .base: "0xA24c159C7f1E4A04dab7c364C2A8b87b3dBa4cd1",
            .zkSync: "0xA24c159C7f1E4A04dab7c364C2A8b87b3dBa4cd1",
            .robinhood: "0xA24c159C7f1E4A04dab7c364C2A8b87b3dBa4cd1",
            .arc: "0xA24c159C7f1E4A04dab7c364C2A8b87b3dBa4cd1",
            .arbitrumOne: "0xA24c159C7f1E4A04dab7c364C2A8b87b3dBa4cd1",
            .gnosis: "0xA24c159C7f1E4A04dab7c364C2A8b87b3dBa4cd1",
            .fantom: "0xA24c159C7f1E4A04dab7c364C2A8b87b3dBa4cd1",
            .ton: "UQAYLATDlfKgn3cKZAgznvowhXzpqgxrIicesxJfo9f6PN3k",
            .tron: "TQzANCd363w5CjRWDtswm8Y5nFPAdnwekF",
            .solana: "5gattKnvu5f1NDHBuZ6VfDXjRrJa9UcAArkZ3ys3e82F",
        ]
    )

    /// The app's screens of the plugins above, each paired with its plugin through `ChainUI.pluginId`. A plugin with
    /// no entry runs with the generic screens.
    static func chainUIs() -> [ChainUI] {
        [
            BitcoinUI(plugin: bitcoin),
            ThorChainUI(plugin: thorChain),
            XrpUI(plugin: xrp),
            StellarUI(plugin: stellar),
            NearUI(plugin: near),
            ZanoUI(plugin: zano),
            MoneroUI(plugin: monero),
            ZcashUI(plugin: zcash),
        ]
    }

    static func initCore(widgetRefresher: IWidgetRefresher) throws {
        try Core.initApp(config: Core.Config(productDefaults: productDefaults), plugins: plugins(), chainUIs: chainUIs(), widgetRefresher: widgetRefresher)
    }

    /// A non-empty string value of the app's Info.plist, or nil.
    private static func infoPlistString(key: String) -> String? {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// A comma-separated value split as is: an empty or missing value gives `[""]`.
    private static func infoPlistList(key: String) -> [String] {
        ((Bundle.main.object(forInfoDictionaryKey: key) as? String) ?? "").components(separatedBy: ",")
    }
}
