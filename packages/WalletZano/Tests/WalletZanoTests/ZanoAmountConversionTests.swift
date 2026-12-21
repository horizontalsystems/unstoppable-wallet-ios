import Foundation
import Testing
@testable import WalletZano
import ZanoKit

struct ZanoAmountConversionTests {
    private let coinRate: Decimal = 1_000_000_000_000

    @Test func rejectsAmountAboveIntMax() {
        #expect(throws: ZanoWalletError.self) {
            try ZanoAdapter.convertToAtomic(amount: .value(10_000_000), coinRate: coinRate)
        }
    }

    @Test func rejectsZero() {
        #expect(throws: ZanoWalletError.self) {
            try ZanoAdapter.convertToAtomic(amount: .value(0), coinRate: coinRate)
        }
    }

    @Test func convertsNormalAmountExactly() throws {
        let amount = try #require(Decimal(string: "1.234567890123"))

        guard case let .value(atomic) = try ZanoAdapter.convertToAtomic(amount: .value(amount), coinRate: coinRate) else {
            Issue.record("not a value amount")
            return
        }

        #expect(atomic == 1_234_567_890_123)
    }
}
