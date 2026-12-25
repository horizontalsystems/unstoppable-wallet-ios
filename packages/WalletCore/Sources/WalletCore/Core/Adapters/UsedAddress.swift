import Foundation

public struct UsedAddress: Hashable {
    let index: Int
    let address: String
    let explorerUrl: URL?
    let transactionsCount: Int?

    public init(index: Int, address: String, explorerUrl: URL?, transactionsCount: Int?) {
        self.index = index
        self.address = address
        self.explorerUrl = explorerUrl
        self.transactionsCount = transactionsCount
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(index)
        hasher.combine(address)
        hasher.combine(explorerUrl?.absoluteString)
        hasher.combine(transactionsCount)
    }
}
