import BigInt
import Foundation
import MarketKit
import ThorChainKit
@testable import WalletCore
@testable import WalletThorChain

enum BondTestSupport {
    static let own = "thor1gldel9ltf7tlmfrtuual8f05z20ds00kwpmr7a"
    static let node = "thor1wd59r6pn0fdaxpu2vcgjypfzr9qh34rhml07ns"
    static let otherNode = "thor1a7vpyxt4wkyl9fdd7mumnt8s6v4akq8ucx450x"
    static let bondModule = "thor17gw75axcnr8747pkanye45pnrwk7p9c3cqncsv"

    static func transaction(
        hash: Character = "A", type: String, memo: String?, incoming: [(String, BigUInt)] = [], outgoing: [(String, BigUInt)] = [],
        status: String = "success", blockHeight: Int64 = 20_222_318, timestamp: Date = Date(timeIntervalSince1970: 1_741_724_296),
        asset: String = "THOR.RUNE"
    ) -> ThorChainKit.Transaction {
        ThorChainKit.Transaction(
            transactionId: ThorChainKit.TransactionID(hash: String(repeating: hash, count: 64))!,
            blockHeight: blockHeight,
            timestamp: timestamp,
            type: type,
            status: status,
            memo: memo,
            incoming: incoming.map { ThorChainKit.CoinTransfer(address: $0.0, asset: asset, amount: $0.1) },
            outgoing: outgoing.map { ThorChainKit.CoinTransfer(address: $0.0, asset: asset, amount: $0.1) }
        )
    }

    static func kit(address: String = own, network: ThorChainKit.Network = .mainnet) throws -> ThorChainKit.Kit {
        let endpoints = try ThorChainKit.EndpointConfiguration(families: [
            ThorChainKit.EndpointFamilyDescriptor(
                id: "bond-test",
                cosmosRestURL: URL(string: "https://bond-rest.example")!,
                cometBftURL: URL(string: "https://bond-rpc.example")!
            ),
        ])
        return try ThorChainKit.Kit.instance(
            address: ThorChainKit.Address(address, network: network), walletId: "bond-\(UUID().uuidString)", endpoints: endpoints
        )
    }
}
