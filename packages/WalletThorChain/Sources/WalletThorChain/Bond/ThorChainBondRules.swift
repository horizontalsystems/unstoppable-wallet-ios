import BigInt
import Foundation

/// The rules THORChain enforces on a bond or an unbond. It keeps the fee of a transaction that breaks one, so they are
/// checked before signing.
enum ThorChainBondRules {
    enum NodeState {
        case none
        case loading
        case loaded
        case notANode
        case failed
    }

    /// `shownBond`: the bond the user saw when asking for all of it. The chain returns the whole present bond, so another
    /// figure needs another look.
    static func error(
        action: ThorChainBondAction, nodeState: NodeState, node: ThorChainNode?, unsettled: Bool, amount: Decimal?, spendable: Decimal, fee: Decimal,
        storedBond: Decimal?, shownBond: Decimal? = nil, decimals: Int
    ) -> ThorChainBondError? {
        if let error = nodeError(action: action, nodeState: nodeState, node: node, unsettled: unsettled) {
            return error
        }

        if let shownBond, let node, node.bonded != shownBond {
            return .bondChanged
        }

        // cut to fit, an unbond of less than one base unit would ask for the whole bond
        if ThorChainBondAmounts.isTooPrecise(amount, decimals: decimals) {
            return .tooPrecise
        }

        // an unbond moves no coins, but still pays the fee from spendable RUNE
        if spendable < fee {
            return .insufficientFee
        }

        if let amount, let available = available(action: action, spendable: spendable, fee: fee, node: node, storedBond: storedBond), amount > available {
            return .insufficientBalance
        }

        return nil
    }

    /// What the amount is taken from: spendable RUNE less the fee, or the bond on the node.
    static func available(action: ThorChainBondAction, spendable: Decimal, fee: Decimal, node: ThorChainNode?, storedBond: Decimal?) -> Decimal? {
        switch action {
        case .bond: return max(spendable - fee, 0)
        case .unbond: return node?.bonded ?? storedBond
        }
    }

    /// The bond the form showed when `amount` covered all of it; nil when the user asks for a part. `earlier`, the figure
    /// the same amount covered before, stays: rewards are added to the bond over time, and measured against a later figure
    /// "all of it" would turn into a part and leave the difference bonded.
    static func shownBond(earlier: Decimal?, action: ThorChainBondAction, amount: Decimal?, available: Decimal?) -> Decimal? {
        if let earlier {
            return earlier
        }

        guard action == .unbond, let amount, amount > 0, amount == available else {
            return nil
        }

        return amount
    }

    /// Whether a node has to be read once more, as its bond may have moved during the read. A transaction that got its
    /// outcome is reason enough each time. A mere change of the history is one only for the first read: the history can be
    /// published again and again with nothing new for the node, and the form would never leave `loading`.
    static func needsAnotherRead(unsettledBefore: Bool, unsettled: Bool, historyChanged: Bool, followUp: Bool) -> Bool {
        (unsettledBefore && !unsettled) || (historyChanged && !followUp)
    }

    /// Zero asks THORChain for the whole bond, whatever it is by then.
    static func unbondUnits(amount: Decimal, wholeBond: Bool, decimals: Int) throws -> BigUInt {
        guard !wholeBond else {
            return 0
        }

        let units = try ThorChainBondAmounts.baseUnits(amount, decimals: decimals)

        guard units > 0 else {
            throw ThorChainBondError.tooPrecise
        }

        return units
    }

    private static func nodeError(action: ThorChainBondAction, nodeState: NodeState, node: ThorChainNode?, unsettled: Bool) -> ThorChainBondError? {
        switch nodeState {
        case .notANode: return .notANode
        case .failed: return .nodeUnavailable
        case .none, .loading, .loaded: ()
        }

        guard let node else {
            return nil
        }

        if unsettled {
            return .unsettled
        }

        switch action {
        case .bond:
            if !node.canBond {
                return .notWhitelisted
            }
            return node.takesBonds ? nil : .nodeReady
        case .unbond:
            return node.returnsBonds ? nil : .nodeActive
        }
    }
}
