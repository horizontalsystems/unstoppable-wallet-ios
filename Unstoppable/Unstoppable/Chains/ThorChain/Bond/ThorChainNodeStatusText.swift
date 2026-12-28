import WalletCore
import WalletThorChain

extension ThorChainNodeStatus {
    var title: String {
        switch self {
        case .active: return "thorchain.bond.status.active".localized
        case .whitelisted, .standby: return "thorchain.bond.status.not_active".localized
        case .ready: return "thorchain.bond.status.activating".localized
        case .disabled: return "thorchain.bond.status.disabled".localized
        case .unknown: return "thorchain.bond.status.unknown".localized
        }
    }
}
