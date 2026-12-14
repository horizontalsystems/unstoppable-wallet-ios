import WalletCore

/// Receive state for Stellar tokens: a classic asset is received only after its trustline exists.
public final class StellarReceiveAddressService: BaseReceiveAddressService {
    override public func dataStatus(_ dataStatus: DataStatus<DepositAddress>, isMainNet: Bool) -> DataStatus<ReceiveAddress> {
        let assetReceiveAddress = super.dataStatus(dataStatus, isMainNet: isMainNet)
        return assetReceiveAddress.map {
            // same mapping the plugin uses for the adapter's asset; the wallet's token never changes
            guard let assetAddress = $0 as? AssetReceiveAddress,
                  let stellarAddress = assetAddress.address as? StellarDepositAddress,
                  let asset = wallet.token.type.stellarAsset
            else {
                return $0
            }

            return StellarAssetReceiveAddress(
                activated: stellarAddress.assetActivated,
                activationSendData: .stellarTrustlineActivation(asset: asset, token: wallet.token),
                assetAddress
            )
        }
    }
}

public extension StellarReceiveAddressService {
    /// An asset's receive address: `activated` is false until its trustline exists; `activationSendData` is the
    /// `changeTrust` that creates it. `watchAccount` and `coinCode` are inherited.
    final class StellarAssetReceiveAddress: AssetReceiveAddress {
        public let activated: Bool
        public let activationSendData: SendData

        init(activated: Bool, activationSendData: SendData, _ receive: AssetReceiveAddress) {
            self.activated = activated
            self.activationSendData = activationSendData

            super.init(
                address: receive.address,
                token: receive.token,
                isMainNet: receive.isMainNet,
                watchAccount: receive.watchAccount,
                coinCode: receive.coinCode,
                imageUrl: receive.imageUrl
            )
        }
    }
}
