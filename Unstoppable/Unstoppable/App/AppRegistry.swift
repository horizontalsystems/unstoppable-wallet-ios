import Foundation
import MarketKit
import WalletCore
import WalletNear
import WalletSolana
import WalletStellar
import WalletTon
import WalletXrp
#if canImport(WalletZano) // Zano has no Mac Catalyst build, so the Mac app leaves it out
    import WalletZano
#endif

/// The one file of the app that names blockchain plugins and gives each its chain-specific configuration.
enum AppRegistry {
    /// In the order of `BlockchainType.supported`; each extracted family replaces its built-in entry in place.
    static func plugins() -> [BlockchainPlugin] {
        let builtIn = Dictionary(uniqueKeysWithValues: BuiltInPlugins.all().map { ($0.id, $0) })
        let ordered: [BlockchainPlugin?] = [
            builtIn["bitcoin"], builtIn["zcash"], builtIn["monero"], zanoPlugin(), builtIn[BlockchainDescriptor.evmFamily], builtIn["tron"],
            builtIn["thorchain"],
            TonPlugin(),
            StellarPlugin(),
            XrpPlugin(),
            NearPlugin(fastNearApiKey: infoPlistString(key: "FastNearApiKey")),
            SolanaPlugin(alchemyApiKeys: infoPlistList(key: "SolanaAlchemyApiKeys"), jupiterApiKey: infoPlistString(key: "JupiterApiKey")),
        ]
        let plugins = ordered.compactMap { $0 }

        assert(Set(builtIn.keys).isSubset(of: plugins.map(\.id)), "a built-in plugin is missing from AppRegistry.plugins()")

        return plugins
    }

    /// The product choices that name chains.
    static let productDefaults = ProductDefaults(
        newAccountTokenQueries: available([
            TokenQuery(blockchainType: .bitcoin, tokenType: .derived(derivation: .bip84)),
            TokenQuery(blockchainType: .ethereum, tokenType: .native),
            TokenQuery(blockchainType: .zcash, tokenType: .native),
            TokenQuery(blockchainType: .monero, tokenType: .native),
        ]),
        balanceConversionTokenQueries: [
            TokenQuery(blockchainType: .bitcoin, tokenType: .derived(derivation: .bip84)),
            TokenQuery(blockchainType: .ethereum, tokenType: .native),
        ],
        swapPopularTokens: ProductDefaults.SwapPopularTokens(
            nativeBlockchainTypes: [.bitcoin, .ethereum, .monero, .zcash, .tron].filter(isAvailable),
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
        swapFallbackTokenOutQuery: isAvailable(.monero)
            ? TokenQuery(blockchainType: .monero, tokenType: .native)
            : TokenQuery(blockchainType: .ethereum, tokenType: .native),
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

    static func initCore(widgetRefresher: IWidgetRefresher) throws {
        try Core.initApp(config: Core.Config(productDefaults: productDefaults), plugins: plugins(), widgetRefresher: widgetRefresher)
    }

    private static func zanoPlugin() -> BlockchainPlugin? {
        #if canImport(WalletZano)
            ZanoPlugin()
        #else
            nil
        #endif
    }

    /// Chains whose libraries ship no Mac Catalyst build: the Mac app leaves them out of its defaults.
    private static func isAvailable(_ blockchainType: BlockchainType) -> Bool {
        #if targetEnvironment(macCatalyst)
            ![.dash, .zcash, .monero, .zano].contains(blockchainType)
        #else
            true
        #endif
    }

    private static func available(_ queries: [TokenQuery]) -> [TokenQuery] {
        queries.filter { isAvailable($0.blockchainType) }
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
