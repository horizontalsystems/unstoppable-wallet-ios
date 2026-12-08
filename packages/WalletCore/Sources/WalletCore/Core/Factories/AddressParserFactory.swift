import BitcoinCashKit
import BitcoinCore
import BitcoinKit
import DashKit
import ECashKit
import LitecoinKit
import MarketKit
import ZODLSwiftWalletSDK

public enum AddressParserFactory {
    static func parser(blockchainType: BlockchainType?, tokenType: TokenType?) -> AddressUriParser {
        AddressUriParser(blockchainType: blockchainType, tokenType: tokenType)
    }

    static func parserChainHandlers(blockchainType: BlockchainType, filter: ParserFilter? = nil, withEns: Bool = true) -> [IAddressParserItem] {
        if let capability = Core.instance?.registry.addressCapability(for: blockchainType) {
            return capability.addressParserItems(blockchainType: blockchainType, withEns: withEns, filter: filter)
        }

        switch blockchainType {
        case .bitcoin, .dash, .litecoin, .bitcoinCash, .ecash:
            let scriptConverter = ScriptConverter()

            let specificAddressConverter: IAddressConverter?
            let network: INetwork
            switch blockchainType {
            case .dash:
                network = DashKit.MainNet()
                specificAddressConverter = nil
            case .litecoin:
                network = LitecoinKit.MainNet()
                specificAddressConverter = SegWitBech32AddressConverter(prefix: network.bech32PrefixPattern, scriptConverter: scriptConverter)
            case .bitcoinCash:
                network = BitcoinCashKit.MainNet()
                specificAddressConverter = CashBech32AddressConverter(prefix: network.bech32PrefixPattern)
            case .ecash:
                network = ECashKit.MainNet()
                specificAddressConverter = CashBech32AddressConverter(prefix: network.bech32PrefixPattern)
            default:
                network = BitcoinKit.MainNet()
                specificAddressConverter = SegWitBech32AddressConverter(prefix: network.bech32PrefixPattern, scriptConverter: scriptConverter)
            }
            let base58AddressConverter = Base58AddressConverter(addressVersion: network.pubKeyHash, addressScriptVersion: network.scriptHash)

            let addressConverterChain = AddressConverterChain()
            addressConverterChain.prepend(addressConverter: base58AddressConverter)
            if let specificAddressConverter {
                addressConverterChain.prepend(addressConverter: specificAddressConverter)
            }

            let bitcoinTypeParserItem = BitcoinAddressParserItem(blockchainType: blockchainType, parserType: .converter(addressConverterChain))

            var handlers = [IAddressParserItem]()
            handlers.append(bitcoinTypeParserItem)
            if withEns,
               let rpcSource = Core.shared.evmSyncSourceManager.httpRpcSource(blockchainType: .ethereum),
               let ensAddressParserItem = EnsAddressParserItem(rpcSource: rpcSource, rawAddressParserItem: bitcoinTypeParserItem)
            {
                handlers.append(ensAddressParserItem)
            }

            return handlers
        case .ethereum, .gnosis, .fantom, .polygon, .arbitrumOne, .avalanche, .optimism, .binanceSmartChain, .base, .zkSync, .robinhood, .arc:
            let evmAddressParserItem = EvmAddressParser(blockchainType: blockchainType)

            var handlers = [IAddressParserItem]()
            handlers.append(evmAddressParserItem)
            if withEns,
               let rpcSource = Core.shared.evmSyncSourceManager.httpRpcSource(blockchainType: .ethereum),
               let ensAddressParserItem = EnsAddressParserItem(rpcSource: rpcSource, rawAddressParserItem: evmAddressParserItem)
            {
                handlers.append(ensAddressParserItem)
            }

            return handlers
        case .tron:
            return [TronAddressParser()]
        case .zcash:
            let network = ZcashNetworkBuilder.network(for: ZcashAdapter.networkType)
            let validator = ZcashAddressValidator(network: network)

            let addressType: ZcashAdapter.AddressType? = filter.map {
                switch $0 {
                case .transparentOnly: return .transparent
                case .shieldedOnly: return .shielded
                }
            }
            let zcashParserItem = ZcashAddressParserItem(parserType: .validator(validator), addressType: addressType)

            var handlers: [IAddressParserItem] = [zcashParserItem]
            // name services only where ENS runs (send, contacts), as on Android; the ZNS indexer is mainnet only
            if withEns, ZcashAdapter.networkType == .mainnet {
                let resolver = ZnsResolver(networkManager: Core.shared.networkManager)
                handlers.append(ZnsAddressParserItem(resolver: resolver, rawAddressParserItem: zcashParserItem))
            }

            return handlers
        case .monero, .zano, .ton, .solana, .stellar, .xrp, .near, .thorChain, .mayaChain, .unsupported: return []
        }
    }

    static func parserChain(blockchainType: BlockchainType?, filter: ParserFilter? = nil, withEns: Bool = true) -> AddressParserChain {
        if let blockchainType {
            return AddressParserChain().append(handlers: parserChainHandlers(blockchainType: blockchainType, filter: filter, withEns: withEns))
        }

        var handlers = [IAddressParserItem]()
        for blockchainType in BlockchainType.supported {
            handlers.append(contentsOf: parserChainHandlers(blockchainType: blockchainType, filter: filter, withEns: withEns))
        }

        return AddressParserChain().append(handlers: handlers)
    }
}

public extension AddressParserFactory {
    /// The kinds of address a field accepts on a chain with transparent and shielded addresses; a parser of another
    /// chain ignores it.
    enum ParserFilter: Equatable {
        case transparentOnly
        case shieldedOnly
        // can be updated with btc addresses (like Only Legacy or SegWit)
    }
}
