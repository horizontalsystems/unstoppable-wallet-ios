import Combine
import Foundation
import MarketKit
import RxSwift

public class AdapterManager {
    /// Delays before creating the missing adapters again after an EVM kit could not open its databases.
    private static let evmKitRetryDelays: [TimeInterval] = [2, 5, 15]

    private let disposeBag = DisposeBag()

    private let adapterFactory: AdapterFactory
    private let walletManager: WalletManager
    private let evmBlockchainManager: EvmBlockchainManager
    private let tronKitManager: TronKitManager
    private let registry: BlockchainRegistry

    private let adapterDataReadySubject = PassthroughSubject<AdapterData, Never>()
    private var cancellables = Set<AnyCancellable>()

    private let queue = DispatchQueue(label: "\(AppConfig.label).adapter_manager", qos: .userInitiated)
    private let lifecycleQueue = DispatchQueue(label: "\(AppConfig.label).adapter_manager.lifecycle", qos: .userInitiated)
    private var _adapterData = AdapterData(adapterMap: [:], account: nil)

    // Used on `lifecycleQueue` only. The methods below that start with an underscore run there too.
    private var evmKitRetryAttempt = 0
    private var evmKitRetryWorkItem: DispatchWorkItem?
    /// The chains whose kit could not be opened for the active account since the last reset.
    private var failedEvmBlockchainTypes = Set<BlockchainType>()

    init(adapterFactory: AdapterFactory, walletManager: WalletManager, evmBlockchainManager: EvmBlockchainManager,
         tronKitManager: TronKitManager, registry: BlockchainRegistry,
         btcBlockchainManager: BtcBlockchainManager)
    {
        self.adapterFactory = adapterFactory
        self.walletManager = walletManager
        self.evmBlockchainManager = evmBlockchainManager
        self.tronKitManager = tronKitManager
        self.registry = registry

        walletManager.adapterManager = self

        // Before the wallets are observed, so the failures of the first adapters are not missed.
        for blockchain in evmBlockchainManager.allBlockchains {
            if let manager = try? evmBlockchainManager.evmKitManager(blockchainType: blockchain.type) {
                subscribe(disposeBag, manager.evmKitUpdatedObservable) { [weak self] in self?.handleUpdatedEvmKit(blockchainType: blockchain.type) }
                subscribe(ConcurrentDispatchQueueScheduler(qos: .userInitiated), disposeBag, manager.evmKitCreationFailedObservable) { [weak self] in
                    self?.handleFailedEvmKit(blockchainType: blockchain.type, accountId: $0)
                }
            }
        }

        walletManager.activeWalletDataUpdatedObservable
            .subscribe(onNext: { [weak self] data in
                if data.account != nil {
                    self?.handleUpdatedWalletData()
                }
            })
            .disposed(by: disposeBag)

        subscribe(disposeBag, btcBlockchainManager.restoreModeUpdatedObservable) { [weak self] in self?.handleUpdatedRestoreMode(blockchainType: $0) }
        subscribe(disposeBag, tronKitManager.tronKitUpdatedObservable) { [weak self] in self?.handleUpdatedEvmKit(blockchainType: .tron) }
        for capability in registry.adapterCapabilities {
            capability.adaptersInvalidated
                .receive(on: DispatchQueue.global(qos: .userInitiated))
                .sink { [weak self] in
                    self?.recreateAdapter(blockchainType: $0)
                }
                .store(in: &cancellables)
        }
    }

    /// The state queue protects snapshots only. All adapter lifecycle calls,
    /// including stops for discarded work, run on the same serial executor.
    func detachAdapters(drained: (() -> Void)?) {
        let empty = AdapterData(adapterMap: [:], account: nil)
        let previous = queue.sync {
            let previous = _adapterData
            _adapterData = empty
            return previous
        }
        lifecycleQueue.async { [weak self] in
            self?._resetEvmKitRetry()
            previous.adapterMap.values.forEach { $0.stop() }
            if let drained {
                DispatchQueue.main.async { drained() }
            }
        }
        adapterDataReadySubject.send(empty)
    }

    private func initAdapters(generation: UUID) {
        guard walletManager.activeGeneration == generation else { return }
        let data = walletManager.activeWalletData
        guard walletManager.isCurrent(account: data.account, generation: generation) else { return }
        var newAdapterMap = adapterData.adapterMap
        var created = [IAdapter]()
        var committed = false
        defer {
            if !committed {
                created.forEach { $0.stop() }
            }
        }

        for wallet in data.wallets where newAdapterMap[wallet] == nil {
            guard walletManager.activeGeneration == generation else { return }
            if let adapter = adapterFactory.adapter(wallet: wallet) {
                created.append(adapter)
                guard walletManager.activeGeneration == generation else { return }
                newAdapterMap[wallet] = adapter
                adapter.start()
            }
        }

        var removedAdapters = [IAdapter]()
        for wallet in Array(newAdapterMap.keys) {
            guard !data.wallets.contains(wallet), let adapter = newAdapterMap.removeValue(forKey: wallet) else {
                continue
            }

            removedAdapters.append(adapter)
        }

        committed = queue.sync {
            guard walletManager.isCurrent(account: data.account, generation: generation) else { return false }
            _adapterData = AdapterData(adapterMap: newAdapterMap, account: data.account)
            return true
        }
        guard committed else { return }
        publishAdapterData(generation: generation)
        removedAdapters.forEach { $0.stop() }
    }

    private func publishAdapterData(generation: UUID) {
        DispatchQueue.main.async { [weak self] in
            guard let self, walletManager.activeGeneration == generation else { return }
            let data = adapterData
            guard walletManager.isCurrent(account: data.account, generation: generation) else { return }
            adapterDataReadySubject.send(data)
        }
    }

    /// New wallet data starts the EVM retries afresh, unlike `initMissingAdapters`, which a plugin (Monero) calls while
    /// failed EVM chains may still be waiting for their next attempt.
    private func handleUpdatedWalletData() {
        guard let generation = walletManager.activeGeneration else { return }
        lifecycleQueue.async { [weak self] in
            guard let self, walletManager.activeGeneration == generation else { return }
            _resetEvmKitRetry()
            initAdapters(generation: generation)
        }
    }

    private func _resetEvmKitRetry() {
        evmKitRetryWorkItem?.cancel()
        evmKitRetryWorkItem = nil
        evmKitRetryAttempt = 0
        failedEvmBlockchainTypes = []
    }

    /// Forgets the failure of one chain. The scheduled retry and the attempt count are reset only when no chain is left.
    private func _resetEvmKitRetry(blockchainType: BlockchainType) {
        failedEvmBlockchainTypes.remove(blockchainType)

        if failedEvmBlockchainTypes.isEmpty {
            _resetEvmKitRetry()
        }
    }

    private func handleFailedEvmKit(blockchainType: BlockchainType, accountId: String) {
        guard let generation = walletManager.activeGeneration else { return }
        lifecycleQueue.async { [weak self] in
            guard let self, walletManager.activeGeneration == generation, walletManager.activeWalletData.account?.id == accountId else {
                return
            }

            failedEvmBlockchainTypes.insert(blockchainType)
            _scheduleEvmKitRetry(generation: generation)
        }
    }

    /// The attempts are counted for all chains together and are not reset when a kit is created: a kit that is not kept by
    /// any adapter is created again on each retry, which would make the retries of another chain endless.
    private func _scheduleEvmKitRetry(generation: UUID) {
        guard evmKitRetryWorkItem == nil, evmKitRetryAttempt < Self.evmKitRetryDelays.count else {
            return
        }

        let delay = Self.evmKitRetryDelays[evmKitRetryAttempt]
        evmKitRetryAttempt += 1

        let workItem = DispatchWorkItem { [weak self] in
            guard let self else {
                return
            }

            // First, so a skipped item does not block the next schedule. Runs on `lifecycleQueue`, where a replaced item is
            // cancelled before it can start, so the field still holds this item.
            evmKitRetryWorkItem = nil

            guard walletManager.activeGeneration == generation else {
                return
            }

            // The failure may have been caused by another caller, or the adapters may have been created since.
            if _hasFailedEvmWallets(blockchainTypes: failedEvmBlockchainTypes) {
                initAdapters(generation: generation)
            }
        }

        evmKitRetryWorkItem = workItem
        lifecycleQueue.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    /// Whether an active wallet has no adapter because the kit of its chain could not be opened. Wallets that have none for
    /// another reason, such as an invalid private key, are not counted: creating their adapters again would not help.
    private func _hasFailedEvmWallets(blockchainTypes: Set<BlockchainType>) -> Bool {
        let failedBlockchainTypes = failedEvmBlockchainTypes.intersection(blockchainTypes)

        guard !failedBlockchainTypes.isEmpty else {
            return false
        }

        let adapterMap = queue.sync { _adapterData.adapterMap }
        return walletManager.activeWallets.contains { failedBlockchainTypes.contains($0.token.blockchainType) && adapterMap[$0] == nil }
    }

    /// Called on pull-to-refresh and when the app becomes active, also after the automatic retries are used up.
    private func _retryFailedEvmKits(generation: UUID) {
        let blockchainTypes = failedEvmBlockchainTypes

        guard _hasFailedEvmWallets(blockchainTypes: blockchainTypes) else {
            return
        }

        for blockchainType in blockchainTypes {
            try? evmBlockchainManager.evmKitManager(blockchainType: blockchainType).resetOpenFailure()
        }

        _resetEvmKitRetry()
        initAdapters(generation: generation)
    }

    /// Also creates the adapters of a chain whose kit could not be opened before, such as after a sync source change. Used
    /// for Tron as well, which has no EVM retry state.
    private func handleUpdatedEvmKit(blockchainType: BlockchainType) {
        guard let generation = walletManager.activeGeneration else { return }
        lifecycleQueue.async { [weak self] in
            guard let self, walletManager.activeGeneration == generation else { return }
            let isEvm = blockchainType != .tron
            let hasRemoved = _removeAdapters { $0.token.blockchainType == blockchainType }
            let hasFailed = isEvm && _hasFailedEvmWallets(blockchainTypes: [blockchainType])

            guard hasRemoved || hasFailed else {
                return
            }

            if isEvm {
                _resetEvmKitRetry(blockchainType: blockchainType)
            }

            initAdapters(generation: generation)
        }
    }

    private func handleUpdatedRestoreMode(blockchainType: BlockchainType) {
        refreshAdapters {
            $0.token.blockchain.type == blockchainType && $0.account.origin == .restored
        }
    }

    /// Removes and creates again in one block on `lifecycleQueue`. The wallets are chosen there, so adapters created by a
    /// block queued before this one are refreshed as well.
    private func refreshAdapters(where isIncluded: @escaping (Wallet) -> Bool) {
        guard let generation = walletManager.activeGeneration else { return }
        lifecycleQueue.async { [weak self] in
            guard let self, walletManager.activeGeneration == generation, _removeAdapters(where: isIncluded) else { return }
            initAdapters(generation: generation)
        }
    }

    /// Stops and removes the adapters. They are released on return, outside of `queue`, before new ones are created.
    private func _removeAdapters(where isIncluded: (Wallet) -> Bool) -> Bool {
        let removed = queue.sync {
            _adapterData.adapterMap.keys.filter(isIncluded).compactMap { _adapterData.adapterMap.removeValue(forKey: $0) }
        }
        removed.forEach { $0.stop() }
        return !removed.isEmpty
    }
}

public extension AdapterManager {
    internal var adapterData: AdapterData {
        let data = queue.sync { _adapterData }
        guard let generation = walletManager.activeGeneration,
              walletManager.isCurrent(account: data.account, generation: generation)
        else { return AdapterData(adapterMap: [:], account: nil) }
        return data
    }

    var adapterDataReadyPublisher: AnyPublisher<AdapterData, Never> {
        adapterDataReadySubject.eraseToAnyPublisher()
    }

    func adapter(for wallet: Wallet) -> IAdapter? {
        adapterData.adapterMap[wallet]
    }

    /// Re-emits the current adapter data so consumers (e.g. transaction pools) rebuild against
    /// adapters whose internal scope changed without being recreated - such as a Monero
    /// account switch, which requires no kit restart.
    func reloadAdapterData() {
        guard let generation = walletManager.activeGeneration else { return }
        publishAdapterData(generation: generation)
    }

    func adapter(for token: Token) -> IAdapter? {
        guard let wallet = walletManager.activeWallets.first(where: { $0.token == token }) else { return nil }
        return adapter(for: wallet)
    }

    func balanceAdapter(for wallet: Wallet) -> IBalanceAdapter? {
        adapterData.adapterMap[wallet] as? IBalanceAdapter
    }

    func depositAdapter(for wallet: Wallet) -> IDepositAdapter? {
        adapterData.adapterMap[wallet] as? IDepositAdapter
    }

    /// Re-runs adapter creation for active wallets that don't have an adapter yet
    /// (e.g. one a plugin deferred until its fastest node was resolved).
    func initMissingAdapters() {
        guard let generation = walletManager.activeGeneration else { return }
        lifecycleQueue.async { [weak self] in
            self?.initAdapters(generation: generation)
        }
    }

    func recreateAdapter(blockchainType: BlockchainType) {
        guard let generation = walletManager.activeGeneration else { return }
        lifecycleQueue.async { [weak self] in
            guard let self, walletManager.activeGeneration == generation else { return }
            registry.adapterCapability(for: blockchainType)?.prepareAdapterRecreation(blockchainType: blockchainType)

            refreshAdapters {
                $0.token.blockchain.type == blockchainType
            }
        }
    }

    internal func refresh() {
        guard let generation = walletManager.activeGeneration else { return }
        lifecycleQueue.async {
            guard self.walletManager.activeGeneration == generation else { return }
            self._retryFailedEvmKits(generation: generation)

            for blockchain in self.evmBlockchainManager.allBlockchains {
                guard self.walletManager.activeGeneration == generation else { return }
                try? self.evmBlockchainManager.evmKitManager(blockchainType: blockchain.type).evmKitWrapper?.evmKit.refresh()
            }

            for (_, adapter) in self.adapterData.adapterMap {
                guard self.walletManager.activeGeneration == generation else { return }
                adapter.refresh()
            }

            guard self.walletManager.activeGeneration == generation else { return }
            self.tronKitManager.tronKitWrapper?.tronKit.refresh()

            for capability in self.registry.adapterCapabilities {
                guard self.walletManager.activeGeneration == generation else { return }
                capability.refreshAll()
            }
        }
    }

    internal func refresh(wallet: Wallet) {
        guard let generation = walletManager.activeGeneration else { return }
        lifecycleQueue.async {
            guard self.walletManager.activeGeneration == generation, self.walletManager.isCurrent(account: wallet.account, generation: generation) else { return }
            if let capability = self.registry.adapterCapability(for: wallet.token.blockchainType) {
                capability.refresh(wallet: wallet, adapter: self.adapter(for: wallet))
            } else if let blockchainType = self.evmBlockchainManager.blockchain(token: wallet.token)?.type {
                guard self.walletManager.activeGeneration == generation else { return }
                try? self.evmBlockchainManager.evmKitManager(blockchainType: blockchainType).evmKitWrapper?.evmKit.refresh()
            } else if wallet.token.blockchainType == .tron {
                guard self.walletManager.activeGeneration == generation else { return }
                self.tronKitManager.tronKitWrapper?.tronKit.refresh()
            } else {
                self.adapterData.adapterMap[wallet]?.refresh()
            }
        }
    }
}

public extension AdapterManager {
    struct AdapterData {
        public var adapterMap: [Wallet: IAdapter]
        public let account: Account?
    }
}
