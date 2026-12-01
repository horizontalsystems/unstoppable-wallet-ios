import MarketKit

enum MultiSwapPopularTokenResolver {
    static func tokens(for context: Token?) -> [Token] {
        tokens(marketKit: Core.shared.marketKit, for: context)
    }

    static func tokens(marketKit: IMarketKit, for context: Token?) -> [Token] {
        tokens(marketKit: marketKit, defaults: ProductDefaults.current.swapPopularTokens, for: context)
    }

    static func tokens(marketKit: IMarketKit, defaults: ProductDefaults.SwapPopularTokens, for context: Token?) -> [Token] {
        let baseNativeTypes = defaults.nativeBlockchainTypes
        // priority order: first uid that has a token on a chain becomes that chain's USDT
        let usdtUids = defaults.usdtCoinUids
        let usdcUid = defaults.usdcCoinUid
        let primaryType = defaults.primaryStableBlockchainType

        let nativeTokens = (try? marketKit.tokens(queries: baseNativeTypes.map(\.defaultTokenQuery))) ?? []
        let baseNatives: [Token?] = baseNativeTypes.map { type in
            nativeTokens.first { $0.tokenQuery.id == type.defaultTokenQuery.id }
        }

        let usdtPriority = Dictionary(usdtUids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let stableCoins = (try? marketKit.fullCoins(coinUids: usdtUids + [usdcUid])) ?? []

        let usdt = Dictionary(
            grouping: stableCoins
                .filter { usdtPriority[$0.coin.uid] != nil }
                .sorted { (usdtPriority[$0.coin.uid] ?? .max) < (usdtPriority[$1.coin.uid] ?? .max) }
                .flatMap(\.tokens),
            by: \.blockchainType
        ).compactMapValues(\.first)

        let usdc = Dictionary(
            grouping: stableCoins.first { $0.coin.uid == usdcUid }?.tokens ?? [],
            by: \.blockchainType
        ).compactMapValues(\.first)

        let primaryUsdt = usdt[primaryType]
        let primaryUsdc = usdc[primaryType]
        let tailStables = [primaryUsdt] + defaults.tailStableBlockchainTypes.map { usdt[$0] }

        let ordered: [Token?]
        switch context {
        case nil:
            ordered = baseNatives + [primaryUsdt, primaryUsdc] + tailStables
        case let context? where context.type.isNative:
            let usdtSame = usdt[context.blockchainType] ?? primaryUsdt
            let usdcSame = usdc[context.blockchainType] ?? primaryUsdc
            ordered = [usdtSame, usdcSame] + tailStables + baseNatives
        case let context?:
            // doc rule 1: a base-list native (e.g. ETH for L2 chains) moves to front as a single entry
            let nativeRaw = (try? marketKit.token(query: context.blockchainType.defaultTokenQuery)) ?? nil
            let nativeSame = baseNatives.compactMap { $0 }.first { $0.coin.uid == nativeRaw?.coin.uid } ?? nativeRaw
            let usdtSame = usdt[context.blockchainType] ?? primaryUsdt
            let usdcSame = usdc[context.blockchainType] ?? primaryUsdc
            ordered = [nativeSame] + baseNatives + [usdtSame, usdcSame] + tailStables
        }

        var seenIds = Set<String>()
        var result = [Token]()

        for case let token? in ordered {
            // can't swap into the context token itself; any derivation of the coin counts
            if let context, token.coin.uid == context.coin.uid, token.blockchainType == context.blockchainType {
                continue
            }
            guard seenIds.insert(token.tokenQuery.id).inserted else {
                continue
            }
            result.append(token)
        }

        return result
    }
}
