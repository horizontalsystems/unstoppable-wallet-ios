import Foundation
import MoneroKit
import Testing
@testable import WalletMonero

struct MoneroAmountConversionTests {
    private let coinRate: Decimal = 1_000_000_000_000

    @Test func rejectsAmountAboveIntMax() {
        #expect(throws: MoneroWalletError.self) {
            try MoneroAdapter.convertToPiconero(amount: .value(10_000_000), coinRate: coinRate)
        }
    }

    @Test func rejectsZero() {
        #expect(throws: MoneroWalletError.self) {
            try MoneroAdapter.convertToPiconero(amount: .value(0), coinRate: coinRate)
        }
    }

    @Test func convertsNormalAmountExactly() throws {
        let amount = try #require(Decimal(string: "1.234567890123"))

        guard case let .value(piconero) = try MoneroAdapter.convertToPiconero(amount: .value(amount), coinRate: coinRate) else {
            Issue.record("not a value amount")
            return
        }

        #expect(piconero == 1_234_567_890_123)
    }
}
