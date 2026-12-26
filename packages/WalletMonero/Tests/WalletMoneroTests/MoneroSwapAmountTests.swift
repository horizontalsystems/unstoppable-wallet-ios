import Foundation
import MoneroKit
import Testing
@testable import WalletMonero

/// The amount decisions of a Monero swap: the fee reserve, what an amount the balance cannot pay with it is quoted
/// for, and when an amount is refused for lack of funds.
struct MoneroSwapAmountTests {
    private static let fee = Decimal(string: "0.0001")!

    private static func decimal(_ string: String) -> Decimal {
        Decimal(string: string)!
    }

    private static func isInsufficientFunds(_ error: Error, available: Decimal) -> Bool {
        if case let MoneroCoreError.insufficientFunds(text) = error {
            return text == available.description
        }
        return false
    }

    // MARK: - Reserve priority

    /// The wallet may send the default priority at the tier of medium, which its estimate of the default does not show.
    @Test func defaultPriorityIsReservedAtMedium() {
        #expect(MoneroSwapAmount.reservePriority(.default) == .medium)
        #expect(SendPriority.medium.rawValue == 2)
    }

    @Test(arguments: [SendPriority.low, .medium, .high])
    func chosenPriorityIsReservedAsItIs(priority: SendPriority) {
        #expect(MoneroSwapAmount.reservePriority(priority) == priority)
    }

    // MARK: - Fee reserve

    @Test func reservesOneEstimateAndOneMoreForEveryTwoOutputs() {
        #expect(MoneroSwapAmount.feeReserve(fee: Self.fee, outputs: 1) == Self.decimal("0.0002"))
        #expect(MoneroSwapAmount.feeReserve(fee: Self.fee, outputs: 2) == Self.decimal("0.0002"))
        #expect(MoneroSwapAmount.feeReserve(fee: Self.fee, outputs: 3) == Self.decimal("0.0003"))
        #expect(MoneroSwapAmount.feeReserve(fee: Self.fee, outputs: 10) == Self.decimal("0.0006"))
    }

    @Test func reservesForOneOutputWhenNoneIsReported() {
        #expect(MoneroSwapAmount.feeReserve(fee: Self.fee, outputs: 0) == Self.decimal("0.0002"))
    }

    /// Against wallet2's weights (`estimate_rct_tx_size`, rings of 16): the estimate is priced as 1536 bytes, and a
    /// transfer of n inputs weighs 1536 + 679 (n - 1). The fee is the weight times the fee per byte, rounded up to
    /// the quantum; the reserve is never below it, for a fee per byte that is and one that is not a whole quantum.
    @Test(arguments: [20000, 20001, 80000, 7], [1, 2, 3, 4, 10, 37, 145])
    func reserveCoversTheFeeOfEveryInput(feePerByte: Int, inputs: Int) {
        let quantum = 10000
        func quantized(_ weight: Int) -> Int {
            (weight * feePerByte + quantum - 1) / quantum * quantum
        }

        let estimate = quantized(1536)
        let realFee = quantized(1536 + 679 * (inputs - 1))
        let reserve = MoneroSwapAmount.feeReserve(fee: Decimal(estimate), outputs: inputs)

        #expect(reserve >= Decimal(realFee))
        // and not twice what is needed once there are a few inputs, at a fee the quantum does not dominate
        if inputs >= 4, feePerByte >= 20000 {
            #expect(reserve < Decimal(realFee) * 3 / 2)
        }
    }

    // MARK: - Whole balance

    @Test func wholeBalanceIsQuotedMinusTheReserve() {
        #expect(MoneroSwapAmount.sellAmount(requested: 1, available: 1, reserve: Self.decimal("0.0003")) == Self.decimal("0.9997"))
    }

    /// The lowered amount, sent as an exact value, passes the funds check.
    @Test func loweredWholeBalanceHasEnoughFunds() throws {
        let amount = try #require(MoneroSwapAmount.sellAmount(requested: 1, available: 1, reserve: Self.decimal("0.0003")))

        try MoneroSwapAmount.checkFunds(amount: amount, reserve: Self.decimal("0.0003"), available: 1)
    }

    /// A balance not above the reserve, one smaller than the fee included, is left as entered and refused.
    @Test(arguments: ["0.0002", "0.00015", "0.00005"])
    func wholeBalanceNotAboveTheReserveIsRefused(balance: String) {
        let balance = Self.decimal(balance)

        #expect(MoneroSwapAmount.sellAmount(requested: balance, available: balance, reserve: Self.decimal("0.0002")) == nil)
        #expect { try MoneroSwapAmount.checkFunds(amount: balance, reserve: Self.decimal("0.0002"), available: balance) } throws: {
            Self.isInsufficientFunds($0, available: balance)
        }
    }

    // MARK: - Amount near the balance

    /// The case of the review: ten outputs of 0.1 XMR, 0.99995 entered. The one-input fee fits, the fee of ten inputs
    /// does not; it is quoted as the whole balance is.
    @Test func amountWithinTheReserveOfTheBalanceIsLoweredLikeTheWholeBalance() {
        let reserve = MoneroSwapAmount.feeReserve(fee: Self.decimal("0.00003"), outputs: 10)

        #expect(MoneroSwapAmount.sellAmount(requested: Self.decimal("0.99995"), available: 1, reserve: reserve) == Self.decimal("0.99982"))
    }

    @Test func amountThatLeavesExactlyTheReserveStands() throws {
        #expect(MoneroSwapAmount.sellAmount(requested: Self.decimal("0.9997"), available: 1, reserve: Self.decimal("0.0003")) == nil)
        try MoneroSwapAmount.checkFunds(amount: Self.decimal("0.9997"), reserve: Self.decimal("0.0003"), available: 1)
    }

    // MARK: - Balance read again after the estimate

    /// The amount was the whole balance when the estimate began, and funds arrived meanwhile: it is a partial amount
    /// of the balance read after it, stands as entered and has enough funds.
    @Test func amountThatIsNoLongerNearTheBalanceStands() throws {
        #expect(MoneroSwapAmount.sellAmount(requested: 1, available: 2, reserve: Self.decimal("0.0003")) == nil)
        try MoneroSwapAmount.checkFunds(amount: 1, reserve: Self.decimal("0.0003"), available: 2)
    }

    /// A partial amount when the estimate began, and the balance fell to it meanwhile: it is lowered as the whole
    /// balance is.
    @Test func amountThatBecameTheWholeBalanceIsLowered() {
        #expect(MoneroSwapAmount.sellAmount(requested: 1, available: 1, reserve: Self.decimal("0.0003")) == Self.decimal("0.9997"))
    }

    /// The balance fell below the amount: it is not lowered, and the funds check refuses it.
    @Test func amountAboveABalanceThatFellIsRefused() {
        #expect(MoneroSwapAmount.sellAmount(requested: 1, available: Self.decimal("0.5"), reserve: Self.decimal("0.0003")) == nil)
        #expect { try MoneroSwapAmount.checkFunds(amount: 1, reserve: Self.decimal("0.0003"), available: Self.decimal("0.5")) } throws: {
            Self.isInsufficientFunds($0, available: Self.decimal("0.5"))
        }
    }

    // MARK: - Partial amount

    @Test func partialAmountWithEnoughFundsStands() throws {
        #expect(MoneroSwapAmount.sellAmount(requested: Self.decimal("0.4"), available: 1, reserve: Self.decimal("0.0003")) == nil)
        try MoneroSwapAmount.checkFunds(amount: Self.decimal("0.4"), reserve: Self.decimal("0.0003"), available: 1)
    }

    // MARK: - From the quote to the deposit

    /// The amount the quote was lowered to is the one the order is created for, the one the deposit is built with
    /// as an exact value, and the one the built deposit must pay: ten outputs of 0.1 XMR, 0.99995 entered.
    @Test func theLoweredAmountIsTheOneTheDepositIsBuiltAndCheckedFor() throws {
        let coinRate = Decimal(1_000_000_000_000)
        let reserve = MoneroSwapAmount.feeReserve(fee: Self.decimal("0.00003"), outputs: 10)
        let quoted = try #require(MoneroSwapAmount.sellAmount(requested: Self.decimal("0.99995"), available: 1, reserve: reserve))

        // the confirmation's funds check passes for it, and it is not lowered a second time
        try MoneroSwapAmount.checkFunds(amount: quoted, reserve: reserve, available: 1)
        #expect(MoneroSwapAmount.sellAmount(requested: quoted, available: 1, reserve: reserve) == nil)

        // the deposit is asked for that exact number of piconero
        let requested = try MoneroSwapAmount.piconero(amount: .value(quoted), coinRate: coinRate)
        #expect(requested == 999_820_000_000)

        func deposit(amount: UInt64, fee: UInt64, isSweep: Bool = false) -> MoneroPreparedTransaction {
            MoneroPreparedTransaction(
                id: UUID(), amount: amount, fee: fee, transactionCount: 1, isSweep: isSweep,
                owner: MoneroPreparedSendOwner(adapterId: UUID(), accountId: "account")
            )
        }

        // built with it, at any fee the reserve covers: sent
        try MoneroSwapAmount.verify(prepared: deposit(amount: requested, fee: 130_000_000), requested: requested)
        #expect(Decimal(requested + 130_000_000) / coinRate <= 1)

        // built with the entered amount, or as what the fee leaves of the balance: not sent
        #expect(throws: MoneroSwapError.depositMismatch) {
            try MoneroSwapAmount.verify(prepared: deposit(amount: 999_950_000_000, fee: 30_000_000), requested: requested)
        }
        #expect(throws: MoneroSwapError.depositMismatch) {
            try MoneroSwapAmount.verify(prepared: deposit(amount: requested, fee: 180_000_000, isSweep: true), requested: requested)
        }
    }

    /// An amount that reached the funds check without being lowered (the entered one stood because the balance read
    /// before the preview was larger): refused, never swept.
    @Test(arguments: ["1", "0.9998"])
    func amountThatWasNotLoweredIsRefused(amount: String) {
        #expect { try MoneroSwapAmount.checkFunds(amount: Self.decimal(amount), reserve: Self.decimal("0.0003"), available: 1) } throws: {
            Self.isInsufficientFunds($0, available: 1)
        }
    }
}
