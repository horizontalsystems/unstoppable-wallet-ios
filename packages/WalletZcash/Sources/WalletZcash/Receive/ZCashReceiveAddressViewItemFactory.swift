import Foundation
import WalletCore

class ZCashReceiveAddressViewItemFactory: ReceiveAddressViewItemFactory {
    private let addressType: ZcashReceiveAddressType

    init(addressType: ZcashReceiveAddressType) {
        self.addressType = addressType
    }

    override func networkName(item _: BaseReceiveAddressService.AssetReceiveAddress) -> String {
        String(localized: "deposit.zcash.title", bundle: .module) + ": " + addressType.title
    }

    override func networkIdentifier(item _: BaseReceiveAddressService.AssetReceiveAddress) -> String {
        TestTags.receiveAddressType
    }
}
