import Combine
import Foundation
import RxRelay
import RxSwift

protocol IWalletAdapterServiceDelegate: AnyObject {
    func didPrepareAdapters()
    func didUpdate(balanceData: BalanceData, wallet: Wallet)
    func didUpdate(state: AdapterState, wallet: Wallet)
    func didUpdate(caution: CautionNew?, wallet: Wallet)
}

class WalletAdapterService {
    weak var delegate: IWalletAdapterServiceDelegate?

    private let account: Account
    private let adapterManager: AdapterManager
    private let disposeBag = DisposeBag()
    private var adaptersDisposeBag = DisposeBag()
    private var cancellables = Set<AnyCancellable>()

    private var adapterMap: [Wallet: IBalanceAdapter] = [:]

    private let queue = DispatchQueue(label: "\(AppConfig.label).wallet-adapter-service", qos: .userInitiated)

    init(account: Account, adapterManager: AdapterManager) {
        self.account = account
        self.adapterManager = adapterManager

        adapterManager.adapterDataReadyPublisher
            .receive(on: DispatchQueue.global(qos: .userInitiated))
            .sink { [weak self] adapterData in
                guard adapterData.account == self?.account else {
                    return
                }
                self?.handleAdaptersReady(adapterMap: adapterData.adapterMap)
            }
            .store(in: &cancellables)

        adapterMap = adapterManager.adapterData.adapterMap.compactMapValues { $0 as? IBalanceAdapter }
        subscribeToAdapters()
    }

    private func handleAdaptersReady(adapterMap: [Wallet: IAdapter]) {
        queue.async {
            // Replacing the map can release an old adapter, whose final state must not reach the delegate for a wallet now owned by the new one
            self.adaptersDisposeBag = DisposeBag()
            self.adapterMap = adapterMap.compactMapValues { $0 as? IBalanceAdapter }
            self.subscribeToAdapters()
            self.delegate?.didPrepareAdapters()
        }
    }

    private func subscribeToAdapters() {
        adaptersDisposeBag = DisposeBag()

        for (wallet, adapter) in adapterMap {
            subscribe(adaptersDisposeBag, adapter.balanceDataUpdatedObservable) { [weak self] in
                self?.delegate?.didUpdate(balanceData: $0, wallet: wallet)
            }

            subscribe(adaptersDisposeBag, adapter.balanceStateUpdatedObservable) { [weak self] in
                self?.delegate?.didUpdate(state: $0, wallet: wallet)
            }

            subscribe(adaptersDisposeBag, adapter.cautionUpdatedObservable) { [weak self] in
                self?.delegate?.didUpdate(caution: $0, wallet: wallet)
            }
        }
    }
}

extension WalletAdapterService {
    func isMainNet(wallet: Wallet) -> Bool? {
        queue.sync { adapterMap[wallet]?.isMainNet }
    }

    func balanceData(wallet: Wallet) -> BalanceData? {
        queue.sync { adapterMap[wallet]?.balanceData }
    }

    func balanceCaution(wallet: Wallet) -> CautionNew? {
        queue.sync { adapterMap[wallet]?.caution }
    }

    func state(wallet: Wallet) -> AdapterState? {
        queue.sync { adapterMap[wallet]?.balanceState }
    }

    func refresh() {
        adapterManager.refresh()
    }
}
