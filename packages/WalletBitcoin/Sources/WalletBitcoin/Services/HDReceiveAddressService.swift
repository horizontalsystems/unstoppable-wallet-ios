import WalletCore

/// Receive state for a wallet of the Bitcoin family: the address, with the addresses of each chain the wallet has used.
public final class HDReceiveAddressService: BaseReceiveAddressService {
    private var hdAdapter: BitcoinBaseAdapter? {
        super.adapter as? BitcoinBaseAdapter
    }

    override public func dataStatus(_ dataStatus: DataStatus<DepositAddress>, isMainNet: Bool) -> DataStatus<ReceiveAddress> {
        var usedAddresses = [UsedAddressChain: [UsedAddress]]()
        if let used = hdAdapter?.usedAddresses(change: false), !used.isEmpty {
            usedAddresses[.external] = used
        }
        if let used = hdAdapter?.usedAddresses(change: true), !used.isEmpty {
            usedAddresses[.change] = used
        }

        let assetReceiveAddress = super.dataStatus(dataStatus, isMainNet: isMainNet)

        return assetReceiveAddress.map {
            guard let assetReceiveAddress = $0 as? AssetReceiveAddress else {
                return $0
            }

            return HDAssetReceiveAddress(usedAddresses: usedAddresses, assetReceiveAddress)
        }
    }
}

public extension HDReceiveAddressService {
    final class HDAssetReceiveAddress: AssetReceiveAddress {
        /// The used addresses by chain; a chain with none is absent.
        public let usedAddresses: [UsedAddressChain: [UsedAddress]]?

        init(usedAddresses: [UsedAddressChain: [UsedAddress]]?, _ receive: AssetReceiveAddress) {
            self.usedAddresses = usedAddresses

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
