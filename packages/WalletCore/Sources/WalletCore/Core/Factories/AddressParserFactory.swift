import MarketKit

public enum AddressParserFactory {
    static func parser(blockchainType: BlockchainType?, tokenType: TokenType?) -> AddressUriParser {
        AddressUriParser(blockchainType: blockchainType, tokenType: tokenType)
    }

    static func parserChainHandlers(blockchainType: BlockchainType, filter: ParserFilter? = nil, withEns: Bool = true, isSwapRecipient: Bool = false) -> [IAddressParserItem] {
        if let capability = Core.instance?.registry.addressCapability(for: blockchainType) {
            return capability.addressParserItems(blockchainType: blockchainType, withEns: withEns, filter: filter, isSwapRecipient: isSwapRecipient)
        }

        switch blockchainType {
        case .ethereum, .gnosis, .fantom, .polygon, .arbitrumOne, .avalanche, .optimism, .binanceSmartChain, .base, .zkSync, .robinhood, .arc:
            let evmAddressParserItem = EvmAddressParser(blockchainType: blockchainType)

            var handlers = [IAddressParserItem]()
            handlers.append(evmAddressParserItem)
            if withEns, let ensAddressParserItem = ensParserItem(rawAddressParserItem: evmAddressParserItem) {
                handlers.append(ensAddressParserItem)
            }

            return handlers
        case .tron:
            return [TronAddressParser()]
        case .bitcoin, .bitcoinCash, .ecash, .litecoin, .dash, .zcash, .monero, .zano, .ton, .solana, .stellar, .xrp, .near, .thorChain, .mayaChain, .unsupported: return []
        }
    }

    static func parserChain(blockchainType: BlockchainType?, filter: ParserFilter? = nil, withEns: Bool = true, isSwapRecipient: Bool = false) -> AddressParserChain {
        if let blockchainType {
            return AddressParserChain().append(handlers: parserChainHandlers(blockchainType: blockchainType, filter: filter, withEns: withEns, isSwapRecipient: isSwapRecipient))
        }

        var handlers = [IAddressParserItem]()
        for blockchainType in BlockchainType.supported {
            handlers.append(contentsOf: parserChainHandlers(blockchainType: blockchainType, filter: filter, withEns: withEns))
        }

        return AddressParserChain().append(handlers: handlers)
    }
}

public extension AddressParserFactory {
    /// The parser of ENS names, which hands the address a name resolves to over to the chain's own parser; nil without an
    /// Ethereum RPC source over HTTP. Called after launch, on any thread.
    static func ensParserItem(rawAddressParserItem: IAddressParserItem) -> IAddressParserItem? {
        guard let rpcSource = Core.shared.evmSyncSourceManager.httpRpcSource(blockchainType: .ethereum) else {
            return nil
        }

        return EnsAddressParserItem(rpcSource: rpcSource, rawAddressParserItem: rawAddressParserItem)
    }

    /// The kinds of address a field accepts on a chain with transparent and shielded addresses; a parser of another
    /// chain ignores it.
    enum ParserFilter: Equatable {
        case transparentOnly
        case shieldedOnly
        // can be updated with btc addresses (like Only Legacy or SegWit)
    }
}
