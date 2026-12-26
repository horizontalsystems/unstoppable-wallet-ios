import Foundation
import MoneroKit

/// The amount decisions of a Monero swap, kept apart from the wallet so that they can be tested.
///
/// An amount the balance cannot pay together with its fee reserve is quoted for the balance minus the reserve, and
/// that lowered amount is sent as an exact value, never as a sweep: the provider is told the amount before the
/// transaction exists, and a sweep sends whatever is left after the real fee. An exact value either arrives as promised
/// or is not sent at all.
///
/// The reserve is an upper bound, not the fee. The real fee is known only from a built transaction, and the deposit is
/// built when the order exists (`MoneroSwapBroadcaster.prepare`): before that the deposit address is not known, and a
/// transaction built to another address only to read its fee would not give the fee of the deposit either, since the
/// wallet picks the inputs of each build anew, and their number decides the fee. `verify` then checks the built
/// deposit against the amount the provider was told.
enum MoneroSwapAmount {
    /// The priority whose estimate the reserve is made of. The wallet prices the estimate of the default priority at
    /// the lowest fee tier (`get_base_fee(0)`), but sends it at the tier of `medium` when the pool holds a backlog or
    /// the last blocks are full (`wallet2::adjust_priority` returns 2).
    static func reservePriority(_ priority: SendPriority) -> SendPriority {
        priority == .default ? .medium : priority
    }

    /// What is set aside for the fee of a transfer that may spend every output: an upper bound of that fee.
    ///
    /// `fee` is the wallet's estimate, which is always priced as one input and two outputs: 1536 bytes with rings of
    /// 16 (`estimate_rct_tx_size`). Each further input adds 679 bytes (71 of the input, 576 of its CLSAG, 32 of its
    /// pseudo output), so a transfer of n inputs weighs 1536 + 679 (n - 1) bytes and costs at most
    /// fee x (1 + 0.4421 (n - 1)), rounded up to the fee's quantum. 0.4421 (n - 1) is below n / 2, and the reserve is a
    /// whole multiple of `fee`, hence of the quantum, so fee x (1 + n / 2, rounded up) is not below the real fee. A
    /// transfer split into several transactions costs one more `fee` share per transaction, which the gap between
    /// 0.4421 and 0.5 covers at the 140 or so inputs each of them holds.
    static func feeReserve(fee: Decimal, outputs: Int) -> Decimal {
        let outputs = max(outputs, 1)

        return fee * Decimal(1 + (outputs + 1) / 2)
    }

    /// The amount to quote in place of `requested`, when the balance cannot pay it together with the reserve: the
    /// balance minus the reserve. That covers the whole balance, and every amount so close to it that the fee of the
    /// inputs it needs may not fit. `available` is read after the fee estimate.
    ///
    /// Nil when the entered amount stands: the balance pays it with the reserve, or it is more than the balance or the
    /// balance does not cover the reserve, which the funds check refuses.
    static func sellAmount(requested: Decimal, available: Decimal, reserve: Decimal) -> Decimal? {
        guard requested <= available, requested + reserve > available else {
            return nil
        }

        let amount = available - reserve

        return amount > 0 ? amount : nil
    }

    /// Refuses an amount that, with the fee reserve, is more than the balance: its transaction could be refused by the
    /// wallet after the order is created. `available` is read after the fee estimate.
    static func checkFunds(amount: Decimal, reserve: Decimal, available: Decimal) throws {
        if amount + reserve > available {
            throw MoneroKit.MoneroCoreError.insufficientFunds(available.description)
        }
    }

    /// The amount of a swap's deposit in piconero. A swap never sends "everything": the provider is promised a number.
    static func piconero(amount: MoneroSendAmount, coinRate: Decimal) throws -> UInt64 {
        guard case .value = amount, case let .value(piconero) = try MoneroAdapter.convertToPiconero(amount: amount, coinRate: coinRate) else {
            throw MoneroSwapError.depositMismatch
        }

        return UInt64(piconero)
    }

    /// Refuses a built deposit that does not pay exactly the amount the provider was told: a sweep, whose amount is
    /// what the fee leaves, or any other amount. That the amount and its fee fit the balance needs no check here: the
    /// wallet builds a transaction only from outputs that cover both.
    static func verify(prepared: MoneroPreparedTransaction, requested: UInt64) throws {
        guard !prepared.isSweep, prepared.amount == requested else {
            throw MoneroSwapError.depositMismatch
        }
    }
}
