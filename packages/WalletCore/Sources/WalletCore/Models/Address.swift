import Foundation
import MarketKit

open class Address: Equatable {
    public let raw: String
    let domain: String?
    public let blockchainType: BlockchainType?

    public init(raw: String, domain: String? = nil, blockchainType: BlockchainType? = nil) {
        self.raw = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        self.domain = domain?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.blockchainType = blockchainType
    }

    var title: String {
        domain ?? raw
    }

    public static func == (lhs: Address, rhs: Address) -> Bool {
        lhs.raw == rhs.raw &&
            lhs.domain == rhs.domain && lhs.blockchainType == rhs.blockchainType
    }
}
