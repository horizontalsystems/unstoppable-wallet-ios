import Foundation
import WalletCore
import XrpKit

extension XrpKit.AddressError: @retroactive LocalizedError, @retroactive PluginDescribedError {
    public var pluginErrorDescription: PluginErrorDescription {
        switch self {
        case .invalidFormat: return .invalidAddress
        case .networkMismatch: return .custom(String(localized: "send.xrp.address_error.network_mismatch", bundle: .module))
        case .tagConflict: return .custom(String(localized: "send.xrp.destination_tag.conflict", bundle: .module))
        }
    }
}
