import Foundation
import ZODLSwiftWalletSDK

/// Finds the largest payment the whole balance can fund. The fee of a Zcash payment depends on what it spends
/// (a post-quantum coin weighs ten times a shielded note), so it is not computed here: the wallet is asked to
/// propose the payment, and its answer says what the fee is. The first proposal asks for the whole balance and
/// fails by exactly the fee; the next one asks for the balance less that fee. A third covers a fee that changed
/// with the amount. Nothing here knows the SDK's calls, so the search is tested without a wallet.
enum ZcashMaxSend {
    static let maxProposals = 3

    /// A proposal refused because the balance does not cover the amount and its fee.
    struct Shortfall: Error, Equatable {
        /// What the wallet can spend now.
        let available: Zatoshi
        /// The amount asked for plus the fee it needs.
        let required: Zatoshi
    }

    struct Resolved<P> {
        let amount: Zatoshi
        let proposal: P
    }

    /// - Parameter balance: what the Send form offers as spendable.
    /// - Parameter fee: the fee of a proposal.
    /// - Parameter propose: proposes a payment of the amount; throws `Shortfall` when the balance does not cover it.
    /// - Throws: `ZcashWalletError.insufficientFunds` when no amount is funded, or the error `propose` threw.
    static func resolve<P>(
        balance: Zatoshi,
        fee: (P) -> Zatoshi,
        propose: (Zatoshi) async throws -> P
    ) async throws -> Resolved<P> {
        var budget = balance.amount
        var expectedFee: Int64 = 0
        var best: Resolved<P>?

        for _ in 0 ..< maxProposals {
            let amount = budget - expectedFee
            guard amount > 0 else {
                break
            }

            do {
                let proposal = try await propose(Zatoshi(amount))
                let actualFee = fee(proposal).amount
                if best.map({ $0.amount.amount < amount }) ?? true {
                    best = Resolved(amount: Zatoshi(amount), proposal: proposal)
                }
                // the payment and its fee take the whole budget, or a lower fee cannot be expected
                guard amount + actualFee < budget, actualFee < expectedFee else {
                    break
                }
                expectedFee = actualFee
            } catch let shortfall as Shortfall {
                let neededFee = shortfall.required.amount - amount
                let spendable = min(budget, shortfall.available.amount)
                // no progress: the same budget and no higher fee would fail the same way
                guard neededFee > expectedFee || spendable < budget else {
                    break
                }
                budget = spendable
                expectedFee = max(expectedFee, neededFee)
            }
        }

        guard let best else {
            throw ZcashWalletError.insufficientFunds
        }
        return best
    }
}
