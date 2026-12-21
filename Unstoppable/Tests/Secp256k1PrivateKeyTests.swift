import Foundation
import HsExtensions
import Testing
@testable import WalletCore

struct Secp256k1PrivateKeyTests {
    @Test func acceptsOnlyTheCurveRange() throws {
        let order = try #require("fffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141".hs.hexData)
        let lastValid = try #require("fffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364140".hs.hexData)

        #expect(!Secp256k1PrivateKey.isValid(Data(repeating: 0, count: 32)))
        #expect(Secp256k1PrivateKey.isValid(Data(repeating: 0, count: 31) + Data([1])))
        #expect(Secp256k1PrivateKey.isValid(lastValid))
        #expect(!Secp256k1PrivateKey.isValid(order))
    }

    @Test(arguments: [0, 31, 33])
    func rejectsAnotherLength(count: Int) {
        #expect(!Secp256k1PrivateKey.isValid(Data(repeating: 1, count: count)))
    }
}
