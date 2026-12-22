import Foundation
import WalletCore

/// The addresses the Receive screen offers.
enum ZcashReceiveAddressType: Hashable {
    case shielded
    case transparent
    /// The account's post-quantum transparent address: public on the blockchain, like the transparent one.
    case postQuantum

    var title: String {
        switch self {
        case .shielded: return String(localized: "deposit.address_type.unified", bundle: .module)
        case .transparent: return String(localized: "deposit.address_type.transparent", bundle: .module)
        case .postQuantum: return String(localized: "deposit.address_type.pq_transparent", bundle: .module)
        }
    }

    var description: String {
        switch self {
        case .shielded: return String(localized: "deposit.address_type.unified.description", bundle: .module)
        case .transparent: return String(localized: "deposit.address_type.transparent.description", bundle: .module)
        case .postQuantum: return String(localized: "deposit.address_type.pq_transparent.description", bundle: .module)
        }
    }

    var identifier: String {
        switch self {
        case .shielded: return TestTags.zcashReceiveAddressSelectShielded
        case .transparent: return TestTags.zcashReceiveAddressSelectTransparent
        case .postQuantum: return TestTags.zcashReceiveAddressSelectPqTransparent
        }
    }

    /// The post-quantum address comes last and only for an account that has one.
    static func offered(includesPostQuantum: Bool) -> [ZcashReceiveAddressType] {
        includesPostQuantum ? [.shielded, .transparent, .postQuantum] : [.shielded, .transparent]
    }
}
