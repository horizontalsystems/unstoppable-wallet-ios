import BigInt
import EvmKit
import Foundation
import Testing
@testable import WalletCore

struct EvmFeeBoundaryTests {
    @Test func totalIncludesL1AndWidensBeforeMultiplication() throws {
        let fee = EvmFeeData(gasLimit: 21000, surchargedGasLimit: 21000, l1Fee: 7)
        #expect(try fee.totalFee(gasPrice: .legacy(gasPrice: 10)) == 210_007)
        let total = try fee.totalFee(gasPrice: .legacy(gasPrice: 500_000_000_000_000))
        #expect(total.description == "10500000000000000007")
        #expect(throws: EvmFeeData.FeeError.self) { try fee.totalFee(gasPrice: .legacy(gasPrice: -1)) }
    }

    @Test func invalidPricesAndSurchargesAreRejected() throws {
        let factory = FeeViewItemFactory(scale: .gwei)
        #expect(factory.intValue(value: -1) == nil)
        #expect(factory.intValue(value: Decimal(Int.max)) == nil)
        #expect(factory.intValue(value: Decimal(1) / 10_000_000_000) == nil)
        #expect(try EvmFeeEstimator.addingSurcharge(1, to: 10) == 11)
        #expect(throws: EvmFeeData.FeeError.self) { try EvmFeeEstimator.addingSurcharge(1, to: .max) }
    }
}
