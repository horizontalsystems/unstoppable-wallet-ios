import Foundation
import Testing
import TronKit
@testable import WalletCore

/// The policy that lets a Tron vault deposit be built: a deposit THORChain cannot match by its memo strands
/// the funds, so every unexpected shape must be refused.
struct USwapTronVaultDepositTests {
    private typealias Builder = USwapTronFinalQuoteBuilder
    private typealias Deposit = USwapFinalQuoteFactory.Input.Deposit
    private typealias Execution = USwapMultiSwapApi.Execution

    private static let vault = "TN3W4H6rK2ce4vX9YnFQHwKENnHjoxb3m9"
    private static let otherAddress = "TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t"
    private static let memo = "=:THOR.RUNE:thor1dheycdevq39qlkxs2a6wuuzyn4aqxhve4qxtxt"

    @Test func validRouteYieldsTheVaultAndTheMemoBytes() throws {
        let vaultDeposit = try Builder.vaultDeposit(execution: Self.execution(), deposit: Self.deposit())

        #expect(vaultDeposit.address.base58 == Self.vault)
        #expect(vaultDeposit.memo == Data(Self.memo.utf8))
    }

    @Test func acceptsMemoWithLimitAndAffiliate() throws {
        let memo = "=:THOR.RUNE:thor1dheycdevq39qlkxs2a6wuuzyn4aqxhve4qxtxt:0/1/0:xx:50"
        let vaultDeposit = try Builder.vaultDeposit(execution: Self.execution(memo: memo), deposit: Self.deposit(attachment: .text(memo)))
        #expect(vaultDeposit.memo == Data(memo.utf8))
    }

    @Test(arguments: [
        "", " ", memo + "\n", " " + memo, String(repeating: "a", count: 251),
        "=:THOR.RUNE: thor1", "=:THOR.RUNE\n:thor1", "=:THOR.RUNE:thor1\0", "=:THOR.RUNE:thor1\u{7F}", "=:THOR.RUNE:th\u{00F6}r1",
    ])
    func refusesUndeliverableMemo(memo: String) {
        Self.expectRefusal(execution: Self.execution(memo: memo), deposit: Self.deposit(attachment: .text(memo)))
    }

    @Test func acceptsMemoAtTheLimit() throws {
        let longest = String(repeating: "a", count: 250)
        let accepted = try Builder.vaultDeposit(execution: Self.execution(memo: longest), deposit: Self.deposit(attachment: .text(longest)))
        #expect(accepted.memo.count == 250)
    }

    @Test(arguments: ["", "0xdAC17F958D2ee523a2206206994597C13D831ec7", "bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq"])
    func refusesInboundAddressThatIsNotTron(address: String) {
        Self.expectRefusal(execution: Self.execution(inboundAddress: address), deposit: Self.deposit(address: address))
    }

    @Test func refusesDepositThatIsNotTheRoutes() {
        Self.expectRefusal(execution: Self.execution(), deposit: nil)
        Self.expectRefusal(execution: Self.execution(), deposit: Self.deposit(isStub: true))
        Self.expectRefusal(execution: Self.execution(), deposit: Self.deposit(address: Self.otherAddress))
        Self.expectRefusal(execution: Self.execution(), deposit: Self.deposit(attachment: nil))
        Self.expectRefusal(execution: Self.execution(), deposit: Self.deposit(attachment: .text(Self.memo + "0")))
    }

    @Test func refusesOtherDeliveryShapes() {
        Self.expectRefusal(execution: Self.execution(router: Self.otherAddress), deposit: Self.deposit())
        Self.expectRefusal(execution: Self.execution(shieldedMemoAddress: "u1vault"), deposit: Self.deposit())
        Self.expectRefusal(execution: Self.execution(isMalformed: true), deposit: Self.deposit())
        Self.expectRefusal(
            execution: .transfer(chain: "tron", depositAddress: Self.vault, amount: nil, attachment: .text(Self.memo), unsignedTx: nil),
            deposit: Self.deposit()
        )
        Self.expectRefusal(execution: nil, deposit: Self.deposit())
    }

    @Test func memoFeeIsInTheTotalButNotInTheFeeLimit() {
        let fees: [TronKit.Fee] = [.bandwidth(points: 300, price: 1000), .energy(required: 10, price: 420), .memo(amount: 1_000_000)]

        #expect(fees.calculateTotalFees() == 1_304_200)
        #expect(fees.feeLimit == 304_200)
    }

    private static func expectRefusal(execution: Execution?, deposit: Deposit?, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(sourceLocation: sourceLocation) {
            try Builder.vaultDeposit(execution: execution, deposit: deposit)
        } throws: { error in
            guard case USwapMultiSwapProvider.SwapError.invalidTransactionData = error else {
                return false
            }
            return true
        }
    }

    private static func execution(
        inboundAddress: String = vault,
        memo: String = memo,
        router: String? = nil,
        shieldedMemoAddress: String? = nil,
        isMalformed: Bool = false
    ) -> Execution {
        .thorchainDeposit(
            chain: "tron",
            inboundAddress: inboundAddress,
            memo: memo,
            delivery: .init(
                kind: "transfer", router: router, approval: nil, shieldedMemoAddress: shieldedMemoAddress, unsignedTx: nil, isMalformed: isMalformed
            )
        )
    }

    private static func deposit(
        address: String = vault,
        attachment: USwapMultiSwapApi.Attachment? = .text(memo),
        isStub: Bool = false
    ) -> Deposit {
        Deposit(address: address, attachment: attachment, isStub: isStub)
    }
}
