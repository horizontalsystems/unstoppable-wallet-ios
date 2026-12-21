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
        walletManager.activeWalletDataUpdatedObservable
            .subscribe(onNext: { [weak self] data in
                if data.account != nil {
                    self?.initMissingAdapters()
                }
            })
            .disposed(by: disposeBag)

        for blockchain in evmBlockchainManager.allBlockchains {
            if let manager = try? evmBlockchainManager.evmKitManager(blockchainType: blockchain.type) {
                subscribe(disposeBag, manager.evmKitUpdatedObservable) { [weak self] in self?.handleUpdatedEvmKit(blockchainType: blockchain.type) }
            }
        }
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
        lifecycleQueue.async {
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

    private func handleUpdatedEvmKit(blockchainType: BlockchainType) {
        let wallets = queue.sync { _adapterData.adapterMap.keys }
        refreshAdapters(wallets: wallets.filter { $0.token.blockchainType == blockchainType })
    }

    private func handleUpdatedRestoreMode(blockchainType: BlockchainType) {
        let wallets = queue.sync { _adapterData.adapterMap.keys }

        refreshAdapters(wallets: wallets.filter {
            $0.token.blockchain.type == blockchainType && $0.account.origin == .restored
        })
    }

    private func refreshAdapters(wallets: [Wallet]) {
        guard !wallets.isEmpty, let generation = walletManager.activeGeneration else { return }
        lifecycleQueue.async { [weak self] in
            guard let self, walletManager.activeGeneration == generation else { return }
            let removed = queue.sync {
                wallets.compactMap { self._adapterData.adapterMap.removeValue(forKey: $0) }
            }
            removed.forEach { $0.stop() }
            initAdapters(generation: generation)
        }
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

            let wallets = adapterData.adapterMap.keys

            refreshAdapters(wallets: wallets.filter {
                $0.token.blockchain.type == blockchainType
            })
        }
    }

    internal func refresh() {
        guard let generation = walletManager.activeGeneration else { return }
        lifecycleQueue.async {
            guard self.walletManager.activeGeneration == generation else { return }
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
