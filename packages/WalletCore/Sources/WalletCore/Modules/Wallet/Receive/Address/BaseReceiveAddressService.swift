import Combine
import Foundation
import HsExtensions
import MarketKit

open class BaseReceiveAddressService {
    private let adapterManager = Core.shared.adapterManager
    public let wallet: Wallet

    private var cancellables = Set<AnyCancellable>()
    private var adapterDataCancellable: AnyCancellable?
    /// Serial. Unless a subclass picks another `adapterUpdateQueue`, everything the base class does with the adapter
    /// runs here: the adapter changes, `adapter`, the subscriptions, and the handling of the address updates.
    private let receiveAddressQueue = DispatchQueue(label: "\(AppConfig.label).receive-address-service", qos: .userInitiated)
    /// Guards `_state` and `stateVersion`; the adapter is never read while it is held. Every write claims a version
    /// before it reads the adapter, and is applied only if no write was claimed after it, so the latest read wins.
    private let stateLock = NSLock()
    private var stateVersion = 0
    private var _state: DataStatus<ReceiveAddress> = .loading
    /// Set when the adapter went away, so later adapter data without it keeps the error rather than `.loading`.
    private var adapterWasRemoved = false

    public var state: DataStatus<ReceiveAddress> {
        stateLock.withLock { _state }
    }

    private let stateUpdatedSubject = PassthroughSubject<DataStatus<ReceiveAddress>, Never>()

    public var adapter: IDepositAdapter?
    /// The queue adapter changes arrive on; read once, when the service is created. Serial by default.
    open var adapterUpdateQueue: DispatchQueue {
        receiveAddressQueue
    }

    /// The wallet's adapter is gone: a subclass drops what it holds of it
    open func adapterRemoved() {}

    public init(wallet: Wallet) {
        self.wallet = wallet

        // permanent, unlike `cancellables` which prepare() clears per adapter
        let updateQueue = adapterUpdateQueue
        adapterDataCancellable = adapterManager.adapterDataReadyPublisher
            .receive(on: updateQueue)
            .sink { [weak self] adapterData in
                self?.sync(adapterData: adapterData)
            }

        // Synchronous, so the view model built next reads the address at once, not `.loading`. On the base's own
        // queue it runs there: the service was just created, so that queue cannot be the caller's.
        if updateQueue === receiveAddressQueue {
            receiveAddressQueue.sync {
                sync(adapterData: adapterManager.adapterData)
            }
        } else {
            sync(adapterData: adapterManager.adapterData)
        }
    }

    /// Runs on `adapterUpdateQueue`.
    private func sync(adapterData: AdapterManager.AdapterData) {
        guard let adapter = adapterData.adapterMap[wallet] as? IDepositAdapter else {
            if adapter != nil {
                // Dropped before the error is written, so a late update of the removed adapter cannot replace it.
                clearCancellables()
                adapterRemoved()
                adapter = nil
                adapterWasRemoved = true
                setState(.failed(ReceiveAddressModule.ErrorItem(icon: "not_available", text: AdapterError.noAdapter.localizedDescription)))
            } else if !adapterWasRemoved {
                setState(.loading)
            }
            return
        }

        adapterWasRemoved = false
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
        // Each update re-reads the current adapter's status rather than using the emitted one, on one serial queue: an
        // update handled late still shows the latest address, never an older one. If the adapter was replaced
        // meanwhile, the update still writes, with the replacement's status, since its version may have superseded
        // the replacement's own first read. A removed adapter (no current one) leaves the error in place.
        adapter.receiveAddressPublisher
            .sink { [weak self] _ in
                guard let self else {
                    return
                }

                let version = claimStateVersion()
                receiveAddressQueue.async { [weak self] in
                    guard let self, let current = self.adapter else {
                        return
                    }
                    setState(dataStatus(current.receiveAddressStatus, isMainNet: current.isMainNet), ifLatest: version)
                }
            }
            .store(in: &cancellables)

        // Read at once, so the screen opening now has the address. The version is claimed before the read, so an
        // update read after it wins over it.
        let version = claimStateVersion()
        let status = adapter.receiveAddressStatus
        setState(dataStatus(status, isMainNet: isMainNet), ifLatest: version)
    }

    /// Writes `status` as the latest state (a subclass reads the status itself, as ZCash does).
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

            _state = newState
            stateUpdatedSubject.send(newState)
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

    /// Sends while the state lock is held: a subscriber must hop to its own queue (`.receive(on:)`) before it reads
    /// the service again.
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
