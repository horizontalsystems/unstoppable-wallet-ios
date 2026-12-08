import MarketKit

/// Supplies the address parsers of the plugin's blockchains.
public protocol AddressCapability: BlockchainPlugin {
    /// Raw-address parsers, then name-service parsers when `withEns` is true. Called on any thread.
    func addressParserItems(blockchainType: BlockchainType, withEns: Bool) -> [IAddressParserItem]
    /// The parsers of `addressParserItems(blockchainType:withEns:)`, restricted to the address kinds `filter` names
    /// when the chain has them; nil restricts nothing. Called on any thread.
    func addressParserItems(blockchainType: BlockchainType, withEns: Bool, filter: AddressParserFactory.ParserFilter?) -> [IAddressParserItem]
    /// Payment-link parsers tried before the generic ones, which skip the parse filters (such as a link of the app's
    /// own scheme that names the plugin's chain). A constant; read on any thread.
    var uriParsers: [UriParser] { get }
}

public extension AddressCapability {
    /// The chain has no address kinds to restrict to: the filter is ignored.
    func addressParserItems(blockchainType: BlockchainType, withEns: Bool, filter _: AddressParserFactory.ParserFilter?) -> [IAddressParserItem] {
        addressParserItems(blockchainType: blockchainType, withEns: withEns)
    }

    var uriParsers: [UriParser] {
        []
    }
}
