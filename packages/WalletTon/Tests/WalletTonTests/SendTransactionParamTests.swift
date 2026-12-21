import Foundation
import Testing
import TonSwift
@testable import WalletTon

/// The swap backend's transaction JSON: the network check, the `source` fallback and the per-message parsing.
struct SendTransactionParamTests {
    private static let rawAddress = "0:000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"
    private static let bounceableAddress = "EQAAAQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHx2j"

    private func decode(_ json: String) throws -> SendTransactionParam {
        try JSONDecoder().decode(SendTransactionParam.self, from: Data(json.utf8))
    }

    @Test func mainnetParamDecodes() throws {
        let param = try decode("""
        {
            "network": "-239",
            "valid_until": 1700000000,
            "from": "\(Self.rawAddress)",
            "messages": [
                {"address": "\(Self.bounceableAddress)", "amount": "1500000000", "payload": "te6payload", "stateInit": "te6state"}
            ]
        }
        """)

        let address = try TonSwift.Address.parse(Self.rawAddress)
        #expect(param.network == .mainnet)
        #expect(param.validUntil == 1_700_000_000)
        #expect(param.from == address)

        let message = try #require(param.messages.first)
        #expect(param.messages.count == 1)
        #expect(message.address == address)
        #expect(message.amount == 1_500_000_000)
        #expect(message.bounceable == true)
        #expect(message.payload == "te6payload")
        #expect(message.stateInit == "te6state")
    }

    @Test func sourceFallbackOnTestnet() throws {
        let param = try decode("""
        {"network": "-3", "source": "\(Self.rawAddress)", "messages": []}
        """)

        let address = try TonSwift.Address.parse(Self.rawAddress)
        #expect(param.network == .testnet)
        #expect(param.validUntil == nil)
        #expect(param.from == address)
    }

    @Test(arguments: ["1", "abc"])
    func unknownNetworkIsRejected(network: String) {
        #expect(throws: (any Error).self) {
            try decode("""
            {"network": "\(network)", "from": "\(Self.rawAddress)", "messages": []}
            """)
        }
    }

    @Test func rawAddressHasNoBounceFlag() throws {
        let param = try decode("""
        {
            "network": "-239",
            "from": "\(Self.rawAddress)",
            "messages": [{"address": "\(Self.rawAddress)", "amount": "42"}]
        }
        """)

        let message = try #require(param.messages.first)
        #expect(message.bounceable == nil)
        #expect(message.amount == 42)
        #expect(message.payload == nil)
        #expect(message.stateInit == nil)
    }
}
