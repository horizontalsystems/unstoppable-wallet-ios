import BigInt
import Foundation

/// RUNE amounts as THORChain takes them: whole base units.
///
/// Cutting extra digits off is not harmless: an unbond of less than one base unit would become an unbond of zero, and zero
/// asks THORChain for the whole bond. So such an amount is refused, never rounded.
public enum ThorChainBondAmounts {
    public static func isTooPrecise(_ amount: Decimal?, decimals: Int) -> Bool {
        guard let amount else {
            return false
        }

        return wholeUnits(amount, decimals: decimals) == nil
    }

    /// What is bonded in all; nil while the nodes that list the account have never been read. An empty list is then the
    /// lack of an answer, and a list with a node in it holds only the one just bonded to.
    public static func total(bonds: [ThorChainBond], known: Bool) -> Decimal? {
        known ? bonds.reduce(0) { $0 + $1.amount } : nil
    }

    /// Throws `ThorChainBondError.tooPrecise` when `amount` is not a whole number of base units. Zero is allowed.
    static func baseUnits(_ amount: Decimal, decimals: Int) throws -> BigUInt {
        guard let units = wholeUnits(amount, decimals: decimals), let result = BigUInt("\(units)") else {
            throw ThorChainBondError.tooPrecise
        }

        return result
    }

    private static func wholeUnits(_ amount: Decimal, decimals: Int) -> Decimal? {
        guard !amount.isNaN else {
            return nil
        }

        var units = Decimal(sign: .plus, exponent: decimals, significand: amount)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &units, 0, .plain)

        return rounded == units ? rounded : nil
    }
}
