import Foundation
import Testing
@testable import WalletTon

struct TonEventFeeTests {
    @Test func signedEventFeeUsesFullMagnitude() {
        #expect(TonTransactionRecord.feeAmount(0) == 0)
        #expect(TonTransactionRecord.feeAmount(-1_000_000_000) == 1)
        #expect(TonTransactionRecord.feeAmount(.min) == Decimal(string: "9223372036.854775808"))
    }
}
