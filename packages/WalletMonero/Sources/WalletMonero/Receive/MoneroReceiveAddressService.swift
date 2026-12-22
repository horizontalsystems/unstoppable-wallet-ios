import WalletCore

/// Receive state for a Monero wallet: the address, with the subaddresses the wallet has used.
public final class MoneroReceiveAddressService: BaseReceiveAddressService {
    private var moneroAdapter: MoneroAdapter? {
        super.adapter as? MoneroAdapter
    }

    override public func dataStatus(_ dataStatus: DataStatus<DepositAddress>, isMainNet: Bool) -> DataStatus<ReceiveAddress> {
        let assetReceiveAddress = super.dataStatus(dataStatus, isMainNet: isMainNet)

        return assetReceiveAddress.map {
            guard let assetReceiveAddress = $0 as? AssetReceiveAddress else {
                return $0
            }

            return MoneroAssetReceiveAddress(subAddresses: moneroAdapter?.usedAddresses, assetReceiveAddress)
        }
    }
}

public extension MoneroReceiveAddressService {
    /// The receive address of a Monero wallet. `watchAccount` and `coinCode` are inherited.
    final class MoneroAssetReceiveAddress: AssetReceiveAddress {
        /// The wallet's used subaddresses; nil when the adapter is not Monero's.
        public let subAddresses: [UsedAddress]?

        init(subAddresses: [UsedAddress]?, _ receive: AssetReceiveAddress) {
            self.subAddresses = subAddresses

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
