import Combine
import Foundation
import HsExtensions
import MarketKit

open class BaseReceiveAddressService {
    private let adapterManager = Core.shared.adapterManager
    public let wallet: Wallet

    private var cancellables = Set<AnyCancellable>()
    private var adapterDataCancellable: AnyCancellable?
    /// Serial, so the adapter's address updates are handled one at a time and in order
    private let receiveAddressQueue = DispatchQueue(label: "\(AppConfig.label).receive-address-service", qos: .userInitiated)
    /// Guards `state` writes and `stateVersion`. Every write claims the next version; an update queued on
    /// `receiveAddressQueue` is applied only if no write was claimed after it, so a later write always wins.
    private let stateLock = NSLock()
    private var stateVersion = 0

    public private(set) var state: DataStatus<ReceiveAddress> = .loading {
        didSet {
            stateUpdatedSubject.send(state)
        }
    }

    private let stateUpdatedSubject = PassthroughSubject<DataStatus<ReceiveAddress>, Never>()

    public var adapter: IDepositAdapter?
    /// The queue adapter changes arrive on; read once, when the service is created
    open var adapterUpdateQueue: DispatchQueue {
        .global(qos: .userInitiated)
    }

    /// The wallet's adapter is gone: a subclass drops what it holds of it
    open func adapterRemoved() {}

    public init(wallet: Wallet) {
        self.wallet = wallet

        // permanent, unlike `cancellables` which prepare() clears per adapter
        adapterDataCancellable = adapterManager.adapterDataReadyPublisher
            .receive(on: adapterUpdateQueue)
            .sink { [weak self] adapterData in
                self?.sync(adapterData: adapterData)
            }

        sync(adapterData: adapterManager.adapterData)
    }

    private func sync(adapterData: AdapterManager.AdapterData) {
        guard let adapter = adapterData.adapterMap[wallet] as? IDepositAdapter else {
            if adapter != nil {
                adapterRemoved()
                setState(.failed(ReceiveAddressModule.ErrorItem(icon: "not_available", text: AdapterError.noAdapter.localizedDescription)))
            } else {
                setState(.loading)
            }
            return
        }

        self.adapter = adapter
        prepare(adapter: adapter)
    }

    public func clearCancellables() {
        for cancellable in cancellables {
            cancellable.cancel()
        }
        cancellables.removeAll()
    }

    open func prepare(adapter: IDepositAdapter) {
        clearCancellables()

        let isMainNet = adapter.isMainNet
        // Each update re-reads the adapter's current status rather than the emitted one, on one serial queue, and
        // only for the current adapter: an update handled late still shows the latest address, never an older one.
        adapter.receiveAddressPublisher
            .sink { [weak self, weak adapter] _ in
                guard let self else {
                    return
                }

                let version = claimStateVersion()
                receiveAddressQueue.async { [weak self, weak adapter] in
                    guard let self, let adapter, self.adapter === adapter else {
                        return
                    }
                    setState(dataStatus(adapter.receiveAddressStatus, isMainNet: isMainNet), ifLatest: version)
                }
            }
            .store(in: &cancellables)

        // Read at once, so the screen opening now has the address; queued updates claimed after it still win.
        handleStatus(status: adapter.receiveAddressStatus, isMainNet: isMainNet)
    }

    public func handleStatus(status: DataStatus<DepositAddress>, isMainNet: Bool) {
        setState(dataStatus(status, isMainNet: isMainNet))
    }

    private func claimStateVersion() -> Int {
        stateLock.withLock {
            stateVersion += 1
            return stateVersion
        }
    }

    /// Writes `newState` at once (claiming the next version), or, with `version`, only if no write was claimed since.
    private func setState(_ newState: DataStatus<ReceiveAddress>, ifLatest version: Int? = nil) {
        stateLock.withLock {
            if let version {
                guard version == stateVersion else {
                    return
                }
            } else {
                stateVersion += 1
            }

            state = newState
        }
    }

    open func dataStatus(_ dataStatus: DataStatus<DepositAddress>, isMainNet: Bool) -> DataStatus<ReceiveAddress> {
        dataStatus.map { address in
            AssetReceiveAddress(
                address: address,
                token: wallet.token,
                isMainNet: isMainNet,
                watchAccount: wallet.account.watchAccount,
                coinCode: wallet.coin.code,
                imageUrl: wallet.coin.imageUrl
            )
        }
    }
}

extension BaseReceiveAddressService: IReceiveAddressService {
    var title: String {
        "deposit.receive_coin".localized(wallet.coin.code)
    }

    var coinName: String {
        wallet.coin.name
    }

    var coinType: MarketKit.BlockchainType {
        wallet.token.blockchainType
    }

    public var statusUpdatedPublisher: AnyPublisher<DataStatus<ReceiveAddress>, Never> {
        stateUpdatedSubject.eraseToAnyPublisher()
    }
}

extension BaseReceiveAddressService {
    open class AssetReceiveAddress: ReceiveAddress {
        public let address: DepositAddress
        public let token: Token
        public let isMainNet: Bool
        public let watchAccount: Bool

        public init(address: DepositAddress, token: Token, isMainNet: Bool, watchAccount: Bool, coinCode: String, imageUrl: String?) {
            self.address = address
            self.token = token
            self.isMainNet = isMainNet
            self.watchAccount = watchAccount
            super.init(coinCode: coinCode, imageUrl: imageUrl)
        }

        override public var raw: String {
            address.address
        }
    }

    enum AdapterError: LocalizedError {
        case noAdapter

        var errorDescription: String? {
            switch self {
            case .noAdapter: return "deposit.no_adapter.error".localized
            }
        }
    }
}

extension BaseReceiveAddressService: ICurrentAddressProvider {
    public var address: String? {
        guard let receiveAddress = state.data, let assetReceiveAddress = receiveAddress as? AssetReceiveAddress else {
            return nil
        }

        return assetReceiveAddress.address.address
    }
}

open class ReceiveAddress {
    public let coinCode: String
    public let imageUrl: String?

    public init(coinCode: String, imageUrl: String?) {
        self.coinCode = coinCode
        self.imageUrl = imageUrl
    }

    public var raw: String {
        fatalError("must be overridden")
    }
}
