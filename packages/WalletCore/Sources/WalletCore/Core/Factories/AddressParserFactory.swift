import BitcoinCashKit
import BitcoinCore
import BitcoinKit
#if canImport(DashKit)
    import DashKit
#endif
import ECashKit
import LitecoinKit
import MarketKit
#if canImport(ZODLSwiftWalletSDK)
    import ZODLSwiftWalletSDK
#endif

enum AddressParserFactory {
    static func parser(blockchainType: BlockchainType?, tokenType: TokenType?) -> AddressUriParser {
        AddressUriParser(blockchainType: blockchainType, tokenType: tokenType)
    }

    static func parserChainHandlers(blockchainType: BlockchainType, filter: ParserFilter? = nil, withEns: Bool = true) -> [IAddressParserItem] {
        if let capability = Core.instance?.registry.addressCapability(for: blockchainType) {
            return capability.addressParserItems(blockchainType: blockchainType, withEns: withEns)
        }

        switch blockchainType {
        case .bitcoin, .dash, .litecoin, .bitcoinCash, .ecash:
            let scriptConverter = ScriptConverter()

            let specificAddressConverter: IAddressConverter?
            let network: INetwork
            switch blockchainType {
            case .dash:
                #if canImport(DashKit)
                    network = DashKit.MainNet()
                    specificAddressConverter = nil
                #else
                    return [] // no DashKit on Mac Catalyst
                #endif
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
               let httpSyncSource = Core.shared.evmSyncSourceManager.httpSyncSource(blockchainType: .ethereum),
               let ensAddressParserItem = EnsAddressParserItem(rpcSource: httpSyncSource.rpcSource, rawAddressParserItem: bitcoinTypeParserItem)
            {
                handlers.append(ensAddressParserItem)
            }

            return handlers
        case .ethereum, .gnosis, .fantom, .polygon, .arbitrumOne, .avalanche, .optimism, .binanceSmartChain, .base, .zkSync, .robinhood, .arc:
            let evmAddressParserItem = EvmAddressParser(blockchainType: blockchainType)

            var handlers = [IAddressParserItem]()
            handlers.append(evmAddressParserItem)
            if withEns,
               let httpSyncSource = Core.shared.evmSyncSourceManager.httpSyncSource(blockchainType: .ethereum),
               let ensAddressParserItem = EnsAddressParserItem(rpcSource: httpSyncSource.rpcSource, rawAddressParserItem: evmAddressParserItem)
            {
                handlers.append(ensAddressParserItem)
            }

            return handlers
        case .tron:
            return [TronAddressParser()]
        case .thorChain:
            return [ThorChainAddressParserItem()]
        case .mayaChain:
            return [ThorChainAddressParserItem(blockchainType: .mayaChain, network: .mayaMainnet)]
        case .zcash:
            #if !canImport(ZODLSwiftWalletSDK)
                return [] // no Zcash SDK on Mac Catalyst
            #else
                let network = ZcashNetworkBuilder.network(for: ZcashAdapter.networkType)
                let validator = ZcashAddressValidator(network: network)

                let addressType = filter.flatMap {
                    switch $0 {
                    case let .zCashTypes(type): return type
//                default: return nil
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
            #endif
        case .monero:
            #if canImport(MoneroKit)
                return [MoneroAddressParserItem()]
            #else
                return [] // no MoneroKit on Mac Catalyst
            #endif
        case .zano, .ton, .solana, .stellar, .xrp, .near, .unsupported: return []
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

extension AddressParserFactory {
    enum ParserFilter {
        #if canImport(ZODLSwiftWalletSDK)
            static let zCashTransparentOnly: Self = .zCashTypes(.transparent)

            case zCashTypes(ZcashAdapter.AddressType)
        #endif
        // can be updated with btc addresses (like Only Legacy or SegWit)
    }
}
