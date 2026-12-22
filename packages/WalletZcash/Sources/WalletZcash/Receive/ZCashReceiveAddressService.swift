import Combine
import Foundation
import WalletCore
import ZODLSwiftWalletSDK

class ZCashReceiveAddressService: BaseReceiveAddressService {
    let addressType: ZcashAdapter.AddressType
    private weak var preparedAdapter: ZcashAdapter?
    private var shieldedAddress: ZcashShieldedAddress?
    private var subscription: AnyCancellable?

    override var adapterUpdateQueue: DispatchQueue {
        .main
    }

    init(wallet: Wallet, addressType: ZcashAdapter.AddressType) {
        self.addressType = addressType
        super.init(wallet: wallet)
    }

    override func adapterRemoved() {
        preparedAdapter = nil
        subscription = nil
        shieldedAddress = nil
        adapter = nil
    }

    override func prepare(adapter: IDepositAdapter) {
        guard let zcash = adapter as? ZcashAdapter else {
            adapterRemoved()
            handleStatus(status: .failed(ZcashWalletError.noReceiveAddress), isMainNet: adapter.isMainNet)
            return
        }

        guard preparedAdapter !== zcash else { return }
        preparedAdapter = zcash
        switch addressType {
        case .shielded:
            let address = ZcashShieldedAddress()
            shieldedAddress = address
            subscription = address.$state.sink { [weak self, weak zcash] status in
                guard let self, let zcash, self.adapter === zcash else { return }
                handleStatus(status: status.map(DepositAddress.init), isMainNet: zcash.isMainNet)
            }
            zcash.prepareShieldedAddress(address)
        case .transparent:
            subscription = zcash.receiveAddressPublisher
                .receive(on: DispatchQueue.main)
                .sink { [weak self, weak zcash] _ in
                    guard let self, let zcash, self.adapter === zcash else { return }
                    updateTransparent(zcash)
                }
            updateTransparent(zcash)
        }
    }

    private func updateTransparent(_ adapter: ZcashAdapter) {
        handleStatus(status: DataStatus(data: adapter.tAddress.map { DepositAddress($0.stringEncoded) }), isMainNet: adapter.isMainNet)
    }
}
