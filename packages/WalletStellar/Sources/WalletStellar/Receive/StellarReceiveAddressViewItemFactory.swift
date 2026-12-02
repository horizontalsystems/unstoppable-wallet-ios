import WalletCore

class StellarReceiveAddressViewItemFactory: ReceiveAddressViewItemFactory {
    override func popup(item: Item) -> ReceiveAddressModule.PopupWarningItem? {
        // the popup offers activation, which a watch account cannot sign; the warning row itself stays
        if let item = item as? StellarReceiveAddressService.StellarAssetReceiveAddress, !item.activated, !item.watchAccount {
            return .init(
                title: String(localized: "deposit.stellar.inactive_asset.title", bundle: .module),
                description: .init(text: String(localized: "deposit.stellar.inactive_asset.description \(item.coinCode) \(item.coinCode)", bundle: .module)),
                mode: .activateStellarAsset
            )
        }

        return super.popup(item: item)
    }
}
