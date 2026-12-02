import Foundation
import WalletCore
import XrpKit

extension XrpKit.AddressError: @retroactive LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidFormat: return "send.address.invalid_address".localized
        case .networkMismatch: return String(localized: "send.xrp.address_error.network_mismatch", bundle: .module)
        case .tagConflict: return String(localized: "send.xrp.destination_tag.conflict", bundle: .module)
        }
    }
}
