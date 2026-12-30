import Combine
import Foundation
import MarketKit
import RxSwift

public class AdapterManager {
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

    // Both used on `lifecycleQueue` only. The methods below that start with an underscore run there too.

    private var evmKitRetryState = EvmKitRetryState()
    private var evmKitRetryWorkItems = [BlockchainType: DispatchWorkItem]()

    init(adapterFactory: AdapterFactory, walletManager: WalletManager, evmBlockchainManager: EvmBlockchainManager,
         tronKitManager: TronKitManager, registry: BlockchainRegistry)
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
                subscribe(ConcurrentDispatchQueueScheduler(qos: .userInitiated), disposeBag, manager.publicKeyStoredObservable) { [weak self] in
                    self?.handleStoredPublicKey(blockchainType: blockchain.type, accountId: $0)
                }
            }
        }
        subscribe(ConcurrentDispatchQueueScheduler(qos: .userInitiated), disposeBag, tronKitManager.tronKitCreationFailedObservable) { [weak self] in
            self?.handleFailedEvmKit(blockchainType: .tron, accountId: $0)
        }
        subscribe(ConcurrentDispatchQueueScheduler(qos: .userInitiated), disposeBag, tronKitManager.publicKeyStoredObservable) { [weak self] in
            self?.handleStoredPublicKey(blockchainType: .tron, accountId: $0)
        }

        walletManager.activeWalletDataUpdatedObservable
            .subscribe(onNext: { [weak self] data in
                if data.account != nil {
                    self?.handleUpdatedWalletData()
                }
            })
            .disposed(by: disposeBag)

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

    /// Creates the missing adapters of the active wallets that `isIncluded` accepts, and removes the adapters of wallets that
    /// are no longer active, whatever the filter.
    private func initAdapters(generation: UUID, creating isIncluded: (Wallet) -> Bool = { _ in true }) {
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

        for wallet in data.wallets where newAdapterMap[wallet] == nil && isIncluded(wallet) {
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

    private func _recreateAdapters(blockchainType: BlockchainType, generation: UUID) {
        // A kit shared by the adapters is rebuilt for the adapters created below.
        let capability = registry.adapterCapability(for: blockchainType)
        capability?.prepareAdapterRecreation(blockchainType: blockchainType)

        // The plugin may keep the adapters of some wallets running.
        let isRecreated: (Wallet) -> Bool = { $0.token.blockchainType == blockchainType && (capability?.recreatesAdapter(wallet: $0) ?? true) }
        let hasRemoved = _removeAdapters(where: isRecreated)

        // A pass whenever a wallet to recreate is enabled, even without an adapter yet; none when the
        // blockchain has nothing to remove or create.
        guard hasRemoved || walletManager.activeWalletData.wallets.contains(where: isRecreated) else {
            return
        }

        // Creates the adapters of this blockchain only, so failed EVM chains wait for their own retries.
        initAdapters(generation: generation, creating: isRecreated)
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
        evmKitRetryWorkItems.values.forEach { $0.cancel() }
        evmKitRetryWorkItems = [:]
        evmKitRetryState.reset()
    }

    /// Forgets the failure and the used attempts of one chain, and cancels its scheduled retry.
    private func _resetEvmKitRetry(blockchainType: BlockchainType) {
        evmKitRetryWorkItems.removeValue(forKey: blockchainType)?.cancel()
        evmKitRetryState.reset(blockchainType: blockchainType)
    }

    /// Also used for the Tron kit, which reports only a failure to get its signing key, usually a public key that is not stored
    /// yet, and not a failure to open the kit.
    private func handleFailedEvmKit(blockchainType: BlockchainType, accountId: String) {
        guard let generation = walletManager.activeGeneration else { return }
        lifecycleQueue.async { [weak self] in
            guard let self, walletManager.activeGeneration == generation, walletManager.activeWalletData.account?.id == accountId else {
                return
            }

            evmKitRetryState.recordFailure(blockchainType: blockchainType)
            _scheduleEvmKitRetry(blockchainType: blockchainType, generation: generation)
        }
    }

    /// The kit of a chain package could not be created because the public key of the account is not stored or could not be
    /// looked up. The chain then gets the retries of a failed EVM kit: the delays of `EvmKitRetryState`, and a new start on
    /// pull-to-refresh and when the app becomes active. A request that no adapter waits for, such as an address lookup, changes nothing: a retry creates
    /// adapters only for active wallets of the chain that have none.
    func handleMissingSigningKey(blockchainType: BlockchainType, accountId: String) {
        handleFailedEvmKit(blockchainType: blockchainType, accountId: accountId)
    }

    /// Creates the adapters whose kit was waiting for the public key of the account, without waiting for the scheduled retry.
    /// Used for the chain packages too.
    func handleStoredPublicKey(blockchainType: BlockchainType, accountId: String) {
        guard let generation = walletManager.activeGeneration else { return }
        lifecycleQueue.async { [weak self] in
            guard let self, walletManager.activeGeneration == generation, walletManager.activeWalletData.account?.id == accountId else {
                return
            }

            _resetEvmKitRetry(blockchainType: blockchainType)
            _initAdaptersForRetry(blockchainType: blockchainType, generation: generation)
        }
    }

    /// Each chain has its own attempts, see `EvmKitRetryState`. A chain with a scheduled retry or without attempts left is
    /// not scheduled again.
    private func _scheduleEvmKitRetry(blockchainType: BlockchainType, generation: UUID) {
        guard evmKitRetryWorkItems[blockchainType] == nil, let delay = evmKitRetryState.takeNextDelay(blockchainType: blockchainType) else {
            return
        }

        let workItem = DispatchWorkItem { [weak self] in
            guard let self else {
                return
            }

            // First, so a skipped item does not block the next schedule. Runs on `lifecycleQueue`, where a replaced item is
            // cancelled before it can start, so the field still holds this item.
            evmKitRetryWorkItems[blockchainType] = nil

            guard walletManager.activeGeneration == generation else {
                return
            }

            // The failure may have been caused by another caller, or the adapters may have been created since.
            if _hasFailedEvmWallets(blockchainTypes: [blockchainType]) {
                _initAdaptersForRetry(blockchainType: blockchainType, generation: generation)
            }
        }

        evmKitRetryWorkItems[blockchainType] = workItem
        lifecycleQueue.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    /// Creates the missing adapters of one chain only, so the retry of a chain does not open the kits of the others outside of
    /// their own delays and attempts. Then forgets the chains that have recovered.
    private func _initAdaptersForRetry(blockchainType: BlockchainType, generation: UUID) {
        initAdapters(generation: generation, creating: { $0.token.blockchainType == blockchainType })

        guard walletManager.activeGeneration == generation else {
            return
        }

        // A chain whose active wallets all have adapters now gets its attempts back, see `EvmKitRetryState`.
        let recovered = evmKitRetryState.failedBlockchainTypes.filter { !_hasFailedEvmWallets(blockchainTypes: [$0]) }
        for recoveredType in recovered {
            _resetEvmKitRetry(blockchainType: recoveredType)
        }
    }

    /// Whether an active wallet of one of the chains has no adapter while that chain is marked as failed. Any such wallet
    /// counts, also one without an adapter for another reason, such as an invalid private key: its chain then never gets
    /// its attempts back, and its retries stay bounded.
    private func _hasFailedEvmWallets(blockchainTypes: Set<BlockchainType>) -> Bool {
        let failedBlockchainTypes = evmKitRetryState.failedBlockchainTypes.intersection(blockchainTypes)

        guard !failedBlockchainTypes.isEmpty else {
            return false
        }

        let adapterMap = queue.sync { _adapterData.adapterMap }
        return walletManager.activeWallets.contains { failedBlockchainTypes.contains($0.token.blockchainType) && adapterMap[$0] == nil }
    }

    /// Called on pull-to-refresh and when the app becomes active, also after the automatic retries are used up.
    private func _retryFailedEvmKits(generation: UUID) {
        let blockchainTypes = evmKitRetryState.failedBlockchainTypes

        guard _hasFailedEvmWallets(blockchainTypes: blockchainTypes) else {
            return
        }

        for blockchainType in blockchainTypes {
            // Tron has no EVM manager and no cooldown.
            try? evmBlockchainManager.evmKitManager(blockchainType: blockchainType).resetOpenFailure()
        }

        _resetEvmKitRetry()
        initAdapters(generation: generation)
    }

    /// Also creates the adapters of a chain whose kit could not be opened before, such as after a sync source change, and then
    /// clears the other failed chains that have recovered as well. Creates the adapters of this chain only: the other failed
    /// chains wait for their own retries. Used for Tron too.
    private func handleUpdatedEvmKit(blockchainType: BlockchainType) {
        guard let generation = walletManager.activeGeneration else { return }
        lifecycleQueue.async { [weak self] in
            guard let self, walletManager.activeGeneration == generation else { return }
            let hasRemoved = _removeAdapters { $0.token.blockchainType == blockchainType }

            guard hasRemoved || _hasFailedEvmWallets(blockchainTypes: [blockchainType]) else {
                return
            }

            // A new kit for the chain: its failures start afresh.
            _resetEvmKitRetry(blockchainType: blockchainType)
            _initAdaptersForRetry(blockchainType: blockchainType, generation: generation)
        }
    }

    /// Stops and removes the adapters. They are released on return, outside of `queue`, before new ones are created.
    ///
    /// `isIncluded` may ask a plugin, so it runs outside of `queue`. The map cannot gain adapters in between: they are added
    /// on `lifecycleQueue` only, where this runs. `detachAdapters` can empty it, and then stops those adapters itself.
    private func _removeAdapters(where isIncluded: (Wallet) -> Bool) -> Bool {
        let wallets = queue.sync { Array(_adapterData.adapterMap.keys) }.filter(isIncluded)
        let removed = queue.sync {
            wallets.compactMap { _adapterData.adapterMap.removeValue(forKey: $0) }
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

    /// Recreates the adapters of `blockchainType` that its plugin does not keep (`AdapterCapability.recreatesAdapter`,
    /// every one by default). One block on `lifecycleQueue`, the queue adapters are created on: it runs after a pass in
    /// flight has committed its map (so that pass cannot put back an adapter stopped here, nor finish over a kit rebuilt
    /// here). It ends in a pass whenever an adapter was removed or a wallet to recreate is enabled, even when no adapter of
    /// it is in the map yet (one still being created, or removed by a refresh).
    func recreateAdapter(blockchainType: BlockchainType) {
        guard let generation = walletManager.activeGeneration else { return }
        lifecycleQueue.async { [weak self] in
            guard let self, walletManager.activeGeneration == generation else { return }
            _recreateAdapters(blockchainType: blockchainType, generation: generation)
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

extension AdapterManager {
    /// Per chain, Tron included: whether its manager reported a failed kit creation for the active account, and how many automatic retries it has used.
    ///
    /// Each chain has its own attempts, so the failures of one chain cannot use up the retries of another. They stay bounded:
    /// an attempt is not given back when a kit opens, because a kit that no adapter holds is opened again on each retry.
    /// They are given back only when every active wallet of the chain has an adapter after a retry: then the adapters hold
    /// the kit, and a later failure needs a new kit, created by an account, wallet or sync source change.
    struct EvmKitRetryState {
        /// Delays before creating the missing adapters again after a kit could not be created.
        static let delays: [TimeInterval] = [2, 5, 15]

        private(set) var failedBlockchainTypes = Set<BlockchainType>()
        private var attempts = [BlockchainType: Int]()

        mutating func recordFailure(blockchainType: BlockchainType) {
            failedBlockchainTypes.insert(blockchainType)
        }

        /// The delay of the next retry of the chain, counted as used, or nil when its retries are used up.
        mutating func takeNextDelay(blockchainType: BlockchainType) -> TimeInterval? {
            let attempt = attempts[blockchainType, default: 0]

            guard attempt < Self.delays.count else {
                return nil
            }

            attempts[blockchainType] = attempt + 1
            return Self.delays[attempt]
        }

        mutating func reset(blockchainType: BlockchainType) {
            failedBlockchainTypes.remove(blockchainType)
            attempts[blockchainType] = nil
        }

        mutating func reset() {
            failedBlockchainTypes = []
            attempts = [:]
        }
    }
}
