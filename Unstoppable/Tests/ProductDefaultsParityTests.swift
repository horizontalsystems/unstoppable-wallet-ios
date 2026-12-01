import MarketKit
import Testing
@testable import Unstoppable
@testable import WalletCore

/// Freezes the product choices that name chains, both core's defaults and the app's own, so moving them out
/// of the seven sites that held them cannot change a value. The literals were copied from the deleted lines.
struct ProductDefaultsParityTests {
    @Test func coreDefaults() {
        expectFrozen(ProductDefaults())
    }

    @Test func appDefaults() {
        expectFrozen(AppRegistry.productDefaults)
    }

    private func expectFrozen(_ defaults: ProductDefaults) {
        #expect(defaults.newAccountTokenQueries == [
            TokenQuery(blockchainType: .bitcoin, tokenType: .derived(derivation: .bip84)),
            TokenQuery(blockchainType: .ethereum, tokenType: .native),
            TokenQuery(blockchainType: .zcash, tokenType: .native),
            TokenQuery(blockchainType: .monero, tokenType: .native),
        ])
        #expect(defaults.balanceConversionTokenQueries == [
            TokenQuery(blockchainType: .bitcoin, tokenType: .derived(derivation: .bip84)),
            TokenQuery(blockchainType: .ethereum, tokenType: .native),
        ])

        let popular = defaults.swapPopularTokens
        #expect(popular.nativeBlockchainTypes == [.bitcoin, .ethereum, .monero, .zcash, .tron])
        #expect(popular.usdtCoinUids == [
            "tether",
            "polygon-bridged-usdt-polygon",
            "binance-bridged-usdt-bnb-smart-chain",
            "l2-standard-bridged-usdt-base",
            "arbitrum-bridged-usdt-arbitrum",
        ])
        #expect(popular.usdcCoinUid == "usd-coin")
        #expect(popular.primaryStableBlockchainType == .ethereum)
        #expect(popular.tailStableBlockchainTypes == [.tron, .binanceSmartChain, .base])

        #expect(defaults.swapFallbackTokenInQuery == TokenQuery(blockchainType: .bitcoin, tokenType: .derived(derivation: .bip84)))
        #expect(defaults.swapFallbackTokenOutQuery == TokenQuery(blockchainType: .monero, tokenType: .native))
        #expect(defaults.swapNetworkPriority == [.ethereum, .tron, .binanceSmartChain])

        #expect(defaults.marketSearchBlockchainTypes.map(\.uid) == [
            "arbitrum-one", "avalanche", "base", "binance-smart-chain", "ethereum", "fantom", "gnosis", "harmony", "huobi-token",
            "iotex", "moonriver", "okex-chain", "optimistic-ethereum", "polygon-pos", "solana", "sora", "stellar", "tomochain", "xdai",
            "zksync", "robinhood", "arc",
        ])

        #expect(defaults.donationAddresses == [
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
        ])
    }
}
