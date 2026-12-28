import Foundation

public enum ThorChainNodeStatus: Hashable, Sendable {
    case active
    case ready
    case standby
    case whitelisted
    case disabled
    case unknown
}

/// The account's bond on one node; zero for a node that lists the account as a provider but holds none of its RUNE.
public struct ThorChainBond: Hashable, Sendable {
    public let nodeAddress: String
    public let amount: Decimal
    public let status: ThorChainNodeStatus
}

/// A node as seen from this account.
public struct ThorChainNode: Hashable, Sendable {
    public let address: String
    public let status: ThorChainNodeStatus
    public let operatorFeePercent: Decimal
    /// Only the operator and the bond providers it added may bond.
    public let canBond: Bool
    /// Whether THORChain takes a bond to the node, or returns one, in its present status.
    public let takesBonds: Bool
    public let returnsBonds: Bool
    /// This account's bond, read from the node itself.
    public let bonded: Decimal
    /// The bond of the operator and all providers together.
    public let totalBond: Decimal
    /// This account's part of the node's award if the churn came now, after the operator's fee. An estimate.
    public let pendingReward: Decimal
}

public enum ThorChainBondAction: Hashable, Sendable {
    case bond
    case unbond

    /// The action's name, for a screen title or a button.
    public var title: String {
        switch self {
        case .bond: return String(localized: "thorchain.bond.action.bond", bundle: .module)
        case .unbond: return String(localized: "thorchain.bond.action.unbond", bundle: .module)
        }
    }
}
