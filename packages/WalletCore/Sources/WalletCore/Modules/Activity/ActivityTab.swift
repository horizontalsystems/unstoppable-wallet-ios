import Foundation

enum ActivityTab: String, CaseIterable {
    case transfer
    case swap
    case privateSend = "private_send"

    var title: String {
        "activity.tab.\(rawValue)".localized
    }

    /// nil for the on-chain transfer list, the swap record kinds for the other tabs
    var operations: [Swap.Operation]? {
        switch self {
        case .transfer: nil
        // CrossPay payments are listed with the swaps
        case .swap: [.swap, .splitSwap, .crossPay]
        case .privateSend: [.privateSend]
        }
    }

    var emptyText: String {
        "activity.empty.\(rawValue)".localized
    }
}
