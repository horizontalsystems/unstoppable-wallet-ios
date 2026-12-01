import MarketKit

/// The product choices that name chains: which wallets a new account starts with, which coins the balance
/// converts to, the swap defaults, the market search chains and the donation addresses. An app passes its own
/// through `Core.Config`; the defaults are Unstoppable's.
public struct ProductDefaults {
    /// The swap token picker's popular list.
    public struct SwapPopularTokens {
        /// Native coins listed first with no context token; each by its default token query.
        public let nativeBlockchainTypes: [BlockchainType]
        /// Priority order: the first uid that has a token on a chain becomes that chain's USDT.
        public let usdtCoinUids: [String]
        public let usdcCoinUid: String
        /// The chain whose USDT and USDC stand in where the context chain has none.
        public let primaryStableBlockchainType: BlockchainType
        /// The chains whose USDT follow the primary chain's USDT at the end of the list.
        public let tailStableBlockchainTypes: [BlockchainType]

        public init(
            nativeBlockchainTypes: [BlockchainType] = [.bitcoin, .ethereum, .monero, .zcash, .tron],
            usdtCoinUids: [String] = [
                "tether",
                "polygon-bridged-usdt-polygon",
                "binance-bridged-usdt-bnb-smart-chain",
                "l2-standard-bridged-usdt-base",
                "arbitrum-bridged-usdt-arbitrum",
            ],
            usdcCoinUid: String = "usd-coin",
            primaryStableBlockchainType: BlockchainType = .ethereum,
            tailStableBlockchainTypes: [BlockchainType] = [.tron, .binanceSmartChain, .base]
        ) {
            self.nativeBlockchainTypes = nativeBlockchainTypes
            self.usdtCoinUids = usdtCoinUids
            self.usdcCoinUid = usdcCoinUid
            self.primaryStableBlockchainType = primaryStableBlockchainType
            self.tailStableBlockchainTypes = tailStableBlockchainTypes
        }
    }

    /// Wallets a newly created account starts with, by phrase or by passkey.
    public let newAccountTokenQueries: [TokenQuery]
    /// The coins tapping the balance total cycles through, in order.
    public let balanceConversionTokenQueries: [TokenQuery]
    public let swapPopularTokens: SwapPopularTokens
    /// The default swap pair's tokens when the wallets suggest none.
    public let swapFallbackTokenInQuery: TokenQuery
    public let swapFallbackTokenOutQuery: TokenQuery
    /// Tie-break for the default swap source; chains not listed fall through to the blockchain order.
    public let swapNetworkPriority: [BlockchainType]
    /// The blockchains market advanced search filters by, in order.
    public let marketSearchBlockchainTypes: [BlockchainType]
    public let donationAddresses: [BlockchainType: String]

    public init(
        newAccountTokenQueries: [TokenQuery] = [
            TokenQuery(blockchainType: .bitcoin, tokenType: .derived(derivation: .bip84)),
            TokenQuery(blockchainType: .ethereum, tokenType: .native),
            TokenQuery(blockchainType: .zcash, tokenType: .native),
            TokenQuery(blockchainType: .monero, tokenType: .native),
        ],
        balanceConversionTokenQueries: [TokenQuery] = [
            TokenQuery(blockchainType: .bitcoin, tokenType: .derived(derivation: .bip84)),
            TokenQuery(blockchainType: .ethereum, tokenType: .native),
        ],
        swapPopularTokens: SwapPopularTokens = SwapPopularTokens(),
        swapFallbackTokenInQuery: TokenQuery = TokenQuery(blockchainType: .bitcoin, tokenType: .derived(derivation: .bip84)),
        swapFallbackTokenOutQuery: TokenQuery = TokenQuery(blockchainType: .monero, tokenType: .native),
        swapNetworkPriority: [BlockchainType] = [.ethereum, .tron, .binanceSmartChain],
        marketSearchBlockchainTypes: [BlockchainType] = [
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
        donationAddresses: [BlockchainType: String] = [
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
    ) {
        self.newAccountTokenQueries = newAccountTokenQueries
        self.balanceConversionTokenQueries = balanceConversionTokenQueries
        self.swapPopularTokens = swapPopularTokens
        self.swapFallbackTokenInQuery = swapFallbackTokenInQuery
        self.swapFallbackTokenOutQuery = swapFallbackTokenOutQuery
        self.swapNetworkPriority = swapNetworkPriority
        self.marketSearchBlockchainTypes = marketSearchBlockchainTypes
        self.donationAddresses = donationAddresses
    }

    /// The running app's defaults; Unstoppable's before `Core.instance` is set.
    static var current: ProductDefaults {
        Core.instance?.config.productDefaults ?? ProductDefaults()
    }
}
