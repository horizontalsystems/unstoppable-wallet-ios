import Foundation

/// The two address chains of an HD wallet, the tabs of `UsedAddressesView`.
public enum UsedAddressChain: Int, Comparable {
    case external
    case change

    var title: String {
        switch self {
        case .external: return "receive_used_addresses.external".localized
        case .change: return "receive_used_addresses.change".localized
        }
    }

    var testTag: String {
        switch self {
        case .external: return "external"
        case .change: return "change"
        }
    }

    public static func < (lhs: UsedAddressChain, rhs: UsedAddressChain) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
