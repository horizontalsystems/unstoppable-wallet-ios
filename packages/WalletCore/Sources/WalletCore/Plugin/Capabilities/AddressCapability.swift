import MarketKit

/// Supplies the address parsers of the plugin's blockchains.
public protocol AddressCapability: BlockchainPlugin {
    /// Raw-address parsers, then name-service parsers when `withEns` is true. Called on any thread.
    func addressParserItems(blockchainType: BlockchainType, withEns: Bool) -> [IAddressParserItem]
    /// Payment-link parsers tried before the generic ones, which skip the parse filters (such as a link of the app's
    /// own scheme that names the plugin's chain). A constant; read on any thread.
    var uriParsers: [UriParser] { get }
}

public extension AddressCapability {
    var uriParsers: [UriParser] {
        []
    }
}
