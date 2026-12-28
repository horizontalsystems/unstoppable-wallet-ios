import Foundation
import WalletCore

/// What stands in the way of a bond or an unbond.
public enum ThorChainBondError: Error, Equatable, Sendable {
    case notANode
    case nodeUnavailable
    case notWhitelisted
    case nodeReady
    case nodeActive
    case unsettled
    case bondChanged
    case insufficientFee
    case insufficientBalance
    case tooPrecise

    /// The sentence that explains the error; nil for `insufficientBalance`, which the host words.
    public func text(decimals: Int) -> String? {
        switch self {
        case .notANode: return String(localized: "thorchain.bond.error.not_a_node", bundle: .module)
        case .nodeUnavailable: return String(localized: "thorchain.bond.error.node_unavailable", bundle: .module)
        case .notWhitelisted: return String(localized: "thorchain.bond.error.not_whitelisted", bundle: .module)
        case .nodeReady: return String(localized: "thorchain.bond.error.node_ready", bundle: .module)
        case .nodeActive: return String(localized: "thorchain.bond.error.node_active", bundle: .module)
        case .unsettled: return String(localized: "thorchain.bond.error.unsettled", bundle: .module)
        case .bondChanged: return String(localized: "thorchain.bond.error.bond_changed", bundle: .module)
        case .insufficientFee: return String(localized: "thorchain.bond.error.fee", bundle: .module)
        case .tooPrecise: return String(format: String(localized: "thorchain.bond.error.precision", bundle: .module), decimals)
        case .insufficientBalance: return nil
        }
    }
}

/// The transaction was not signed: the chain would refuse it and keep the fee, or it would not do what the user confirmed.
struct ThorChainBondRefused: PluginDescribedError, Equatable {
    let error: ThorChainBondError
    let decimals: Int

    var pluginErrorDescription: PluginErrorDescription {
        error.text(decimals: decimals).map { .custom($0) } ?? .insufficientBalance
    }
}

/// No node confirmed the broadcast: the transaction may have been sent. The send screen keeps showing this text and
/// signs nothing more.
struct ThorChainBondMaybeSentError: PluginDescribedError, MaybeSentError, UserFacingError {
    var pluginErrorDescription: PluginErrorDescription {
        .custom(String(localized: "thorchain.bond.error.maybe_sent", bundle: .module))
    }
}
