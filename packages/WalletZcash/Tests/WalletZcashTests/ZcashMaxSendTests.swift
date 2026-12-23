import Testing
@testable import WalletZcash
import ZODLSwiftWalletSDK

/// A wallet whose fee depends on the amount only through whether the payment leaves change.
private final class FakeWallet {
    let spendable: Int64
    let fee: Int64
    let feeWithChange: Int64
    private(set) var asked = [Int64]()

    init(spendable: Int64, fee: Int64, feeWithChange: Int64? = nil) {
        self.spendable = spendable
        self.fee = fee
        self.feeWithChange = feeWithChange ?? fee
    }

    /// The proposal is its fee.
    func propose(_ amount: Zatoshi) throws -> Int64 {
        asked.append(amount.amount)
        if amount.amount + fee == spendable {
            return fee
        }
        guard amount.amount + feeWithChange <= spendable else {
            throw ZcashMaxSend.Shortfall(available: Zatoshi(spendable), required: Zatoshi(amount.amount + feeWithChange))
        }
        return feeWithChange
    }
}

struct ZcashMaxSendTests {
    private func resolve(balance: Int64, wallet: FakeWallet) async throws -> ZcashMaxSend.Resolved<Int64> {
        try await ZcashMaxSend.resolve(balance: Zatoshi(balance), fee: { Zatoshi($0) }, propose: { try wallet.propose($0) })
    }

    @Test func wholeBalanceLessTheFeeInTwoProposals() async throws {
        let wallet = FakeWallet(spendable: 42_897_000, fee: 13000)
        let resolved = try await resolve(balance: 42_897_000, wallet: wallet)

        #expect(resolved.amount == Zatoshi(42_884_000))
        #expect(resolved.proposal == 13000)
        #expect(wallet.asked == [42_897_000, 42_884_000])
    }

    @Test func leftoverBelowAnActionGoesToTheFee() async throws {
        // 2000 would do without change, but the 1000 left over then becomes change and costs an action
        let wallet = FakeWallet(spendable: 1_000_000, fee: 2000, feeWithChange: 3000)
        let resolved = try await resolve(balance: 1_000_000, wallet: wallet)

        #expect(resolved.amount == Zatoshi(997_000))
        #expect(resolved.proposal == 3000)
        #expect(wallet.asked == [1_000_000, 997_000])
    }

    @Test func partOfTheBalanceNotSpendableYetIsLeftOut() async throws {
        let wallet = FakeWallet(spendable: 600_000, fee: 2000)
        let resolved = try await resolve(balance: 1_000_000, wallet: wallet)

        #expect(resolved.amount == Zatoshi(598_000))
        #expect(wallet.asked.count <= ZcashMaxSend.maxProposals)
    }

    @Test func neverMoreThanThreeProposals() async throws {
        // a fee that grows with every proposal never settles
        let counter = Counter()
        await #expect(throws: ZcashWalletError.self) {
            _ = try await ZcashMaxSend.resolve(balance: Zatoshi(1_000_000), fee: { (_: Int64) in .zero }) { amount in
                counter.value += 1
                throw ZcashMaxSend.Shortfall(available: Zatoshi(1_000_000), required: Zatoshi(amount.amount + counter.value * 1000))
            }
        }
        #expect(counter.value == ZcashMaxSend.maxProposals)
    }

    @Test func balanceBelowTheFeeIsInsufficient() async throws {
        let wallet = FakeWallet(spendable: 1500, fee: 2000)
        await #expect(throws: ZcashWalletError.self) {
            _ = try await resolve(balance: 1500, wallet: wallet)
        }
        #expect(wallet.asked == [1500])
    }

    @Test func otherErrorsPassThrough() async throws {
        struct Refused: Error {}
        await #expect(throws: Refused.self) {
            _ = try await ZcashMaxSend.resolve(balance: Zatoshi(1000), fee: { (_: Int64) in .zero }) { _ in throw Refused() }
        }
    }

    @Test func bestProposalIsKeptWhenALaterOneFails() async throws {
        let counter = Counter()
        let resolved = try await ZcashMaxSend.resolve(balance: Zatoshi(1_000_000), fee: { (fee: Int64) in Zatoshi(fee) }) { amount -> Int64 in
            counter.value += 1
            counter.asked.append(amount.amount)
            switch counter.value {
            case 1: throw ZcashMaxSend.Shortfall(available: Zatoshi(1_000_000), required: Zatoshi(amount.amount + 5000))
            case 2: return 3000 // funded, and 2000 are left over
            default: throw ZcashMaxSend.Shortfall(available: Zatoshi(1_000_000), required: Zatoshi(amount.amount + 4000))
            }
        }

        #expect(counter.asked == [1_000_000, 995_000, 997_000])
        #expect(resolved.amount == Zatoshi(995_000))
        #expect(resolved.proposal == 3000)
    }
}

private final class Counter {
    var value: Int64 = 0
    var asked = [Int64]()

    // MARK: when the entered amount is replaced

    @Test func theWholeBalanceAsTheAmountSendsEverythingThatCanBeSent() {
        #expect(ZcashSendHandler.sendsWholeBalance(amount: 2, sendableBalance: 2, allowsAmountAdjustment: true))
        #expect(!ZcashSendHandler.sendsWholeBalance(amount: 1, sendableBalance: 2, allowsAmountAdjustment: true))
    }

    @Test func anExactPaymentAboveAFallenBalanceIsNotTheWholeBalance() {
        // 3 was entered while the balance covered it; the balance fell to 2: the payment fails, the rest stays
        #expect(!ZcashSendHandler.sendsWholeBalance(amount: 3, sendableBalance: 2, allowsAmountAdjustment: true))
    }

    @Test func aDepositThatMustGoOutExactIsNeverReduced() {
        // Cross Pay and Private Send: an order for the whole balance fails for want of the fee instead of paying less
        #expect(!ZcashSendHandler.sendsWholeBalance(amount: 2, sendableBalance: 2, allowsAmountAdjustment: false))
        #expect(!ZcashSendHandler.sendsWholeBalance(amount: 3, sendableBalance: 2, allowsAmountAdjustment: false))
    }

    @Test func aDepositDoesNotSpendPostQuantumFunds() {
        #expect(ZcashSendHandler.refusesPublicFunds(allowsAmountAdjustment: false, spendsPublicFunds: true))
        #expect(!ZcashSendHandler.refusesPublicFunds(allowsAmountAdjustment: false, spendsPublicFunds: false))
        // a payment from the send form spends them with a warning
        #expect(!ZcashSendHandler.refusesPublicFunds(allowsAmountAdjustment: true, spendsPublicFunds: true))
    }
}
