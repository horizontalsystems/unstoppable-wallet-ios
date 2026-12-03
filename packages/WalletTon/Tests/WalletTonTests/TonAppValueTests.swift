import Foundation
import Testing
import TonKit
import TonSwift
@testable import WalletCore
@testable import WalletTon

/// The jetton case of the app's `AppValueUnlimitedParityTests`: a jetton value keeps the identity of its jetton.
struct TonAppValueTests {
    /// Encodes as `Jetton`, which has no public initializer
    private struct JettonFields: Encodable {
        let address: TonSwift.Address
        let name: String
        let symbol: String
        let decimals: Int
        let image: String?
        let verification: String
    }

    private static func jetton(seed: String, symbol: String = "USDT") throws -> Jetton {
        let fields = JettonFields(
            address: TonSwift.Address.mock(workchain: 0, seed: seed),
            name: "Tether USD",
            symbol: symbol,
            decimals: 6,
            image: nil,
            verification: "whitelist"
        )

        return try JSONDecoder().decode(Jetton.self, from: JSONEncoder().encode(fields))
    }

    /// A jetton unknown to the coin list keeps its identity: two values compare equal only for the same jetton master
    @Test func jettonValuesAreEqualOnlyForTheSameJetton() throws {
        let jetton = try Self.jetton(seed: "master-a")
        let sameJetton = try Self.jetton(seed: "master-a")
        let otherJetton = try Self.jetton(seed: "master-b")

        #expect(AppValue(jetton: jetton, value: 1) == AppValue(jetton: sameJetton, value: 1))
        #expect(AppValue(jetton: jetton, value: 1) != AppValue(jetton: otherJetton, value: 1))
    }
}
