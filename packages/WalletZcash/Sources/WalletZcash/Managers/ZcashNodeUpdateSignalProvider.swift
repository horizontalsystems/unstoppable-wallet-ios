import Combine
import Foundation
import WalletCore

/// Zcash re-check signal: arms a debounce on .notSynced of the live adapter, disarms on
/// recovery, keeps firing with backoff while the stall persists; re-attaches on adapter rebuild.
class ZcashNodeUpdateSignalProvider {
    private static let debounceInterval: TimeInterval = 15
    private static let initialRetryInterval: TimeInterval = 60
    private static let maxRetryInterval: TimeInterval = 900

    private let updateSignalSubject = PassthroughSubject<Void, Never>()

    private var adapterDataCancellables: [AnyCancellable] = []

    private let queue: DispatchQueue

    // queue-confined
    private var adapterCancellables: [AnyCancellable] = []
    private var stalled = false
    private var pendingWorkItem: DispatchWorkItem?
    private var retryInterval: TimeInterval = ZcashNodeUpdateSignalProvider.initialRetryInterval

    private var cancellables: [AnyCancellable] = []

    init(adapterManager: AdapterManager, appLabel: String, appManager: AppManager) {
        queue = DispatchQueue(label: "\(appLabel).zcash-node-update-signal", qos: .userInitiated)

        // foreground return resets the backoff
        appManager.didBecomeActivePublisher
            .sink { [weak self] in
                self?.queue.async { [weak self] in
                    guard let self else { return }
                    retryInterval = Self.initialRetryInterval
                }
            }
            .store(in: &cancellables)

        adapterManager.adapterDataReadyPublisher
            // on the provider's queue: `attach` mutates queue-confined state
            .receive(on: queue)
            .sink { [weak self] adapterData in
                self?.attach(adapterData: adapterData)
            }
            .store(in: &adapterDataCancellables)
    }

    /// On `queue`.
    private func attach(adapterData: AdapterManager.AdapterData) {
        // adapter set rebuilt (account switch, rescan): drop the old subscription and state
        adapterCancellables = []
        reset()

        let zcashAdapter = adapterData.adapterMap.first { wallet, _ in wallet.token.blockchainType == .zcash }?.value as? ZcashAdapter
        guard let zcashAdapter else { return }

        zcashAdapter.balanceStateUpdatedPublisher
            .sink { [weak self] state in
                self?.queue.async { [weak self] in self?.handle(state: state) }
            }
            .store(in: &adapterCancellables)

        // engine-reported stall: probe right away, no debounce
        zcashAdapter.stallSignalPublisher
            .sink { [weak self] in self?.updateSignalSubject.send() }
            .store(in: &adapterCancellables)
    }

    private func handle(state: AdapterState) {
        switch state {
        case .notSynced:
            guard !stalled else { return }
            stalled = true
            schedule(after: Self.debounceInterval)
        default:
            reset()
        }
    }

    private func schedule(after interval: TimeInterval) {
        pendingWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in self?.fireIfStillStalled() }
        pendingWorkItem = workItem
        queue.asyncAfter(deadline: .now() + interval, execute: workItem)
    }

    private func fireIfStillStalled() {
        guard stalled else { return }

        updateSignalSubject.send()

        schedule(after: retryInterval)
        retryInterval = min(retryInterval * 2, Self.maxRetryInterval)
    }

    private func reset() {
        stalled = false
        pendingWorkItem?.cancel()
        pendingWorkItem = nil
        retryInterval = Self.initialRetryInterval
    }
}

extension ZcashNodeUpdateSignalProvider: IUpdateSignalProvider {
    var updateSignalPublisher: AnyPublisher<Void, Never> {
        updateSignalSubject.eraseToAnyPublisher()
    }
}
