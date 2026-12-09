import Foundation
import WalletCore

class ZCashReceiveAddressViewItemFactory: ReceiveAddressViewItemFactory {
    private let addressType: ZcashAdapter.AddressType

    init(addressType: ZcashAdapter.AddressType) {
        self.addressType = addressType
    }

    override func networkName(item _: BaseReceiveAddressService.AssetReceiveAddress) -> String {
        String(localized: "deposit.zcash.title", bundle: .module) + ": " + addressType.title
    }

    override func networkIdentifier(item _: BaseReceiveAddressService.AssetReceiveAddress) -> String {
        TestTags.receiveAddressType
    }
}

extension ZcashAdapter.AddressType {
    var title: String {
        switch self {
        case .shielded: return String(localized: "deposit.address_type.unified", bundle: .module)
        case .transparent: return String(localized: "deposit.address_type.transparent", bundle: .module)
        }
    }
}
