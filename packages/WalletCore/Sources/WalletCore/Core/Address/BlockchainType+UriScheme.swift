import MarketKit

extension BlockchainType {
    public var uriScheme: String? {
        descriptor?.uriScheme
    }

    /// BCH/eCash keep the scheme prefix as part of the canonical address form;
    /// everything else strips it.
    var removeScheme: Bool {
        descriptor?.removesUriScheme ?? false
    }

    func uriPath(address: String) -> String {
        if let chain = try? Core.shared.evmBlockchainManager.chain(blockchainType: self) {
            return [address, chain.id.description].joined(separator: "@")
        }
        return address
    }
}
