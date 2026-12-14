import WalletCore
import WalletStellar

class StellarReceiveAddressViewItemFactory: ReceiveAddressViewItemFactory {
    override func popup(item: Item) -> ReceiveAddressModule.PopupWarningItem? {
        // the popup offers activation, which a watch account cannot sign; the warning row itself stays
        if let item = item as? StellarReceiveAddressService.StellarAssetReceiveAddress, !item.activated, !item.watchAccount {
            return .init(
                title: "deposit.stellar.inactive_asset.title".localized,
                description: .init(text: "deposit.stellar.inactive_asset.description".localized(item.coinCode, item.coinCode)),
                mode: .activateStellarAsset
            )
        }

        return super.popup(item: item)
    }
}
