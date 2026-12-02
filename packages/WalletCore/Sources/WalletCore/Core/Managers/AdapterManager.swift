import Combine
import Foundation
import MarketKit
import RxSwift
import ZODLSwiftWalletSDK

public class AdapterManager {
    private enum ZcashEndpointValidationError: Error {
        case noActiveAdapter
        case unavailable
    }

    private let disposeBag = DisposeBag()

    private let adapterFactory: AdapterFactory
    private let walletManager: WalletManager
    private let evmBlockchainManager: EvmBlockchainManager
    private let tronKitManager: TronKitManager
    private let tonKitManager: TonKitManager
    private let stellarKitManager: StellarKitManager
    private let zanoKitManager: ZanoKitManager
    private let solanaKitManager: SolanaKitManager
    private let xrpKitManager: XrpKitManager
    private let registry: BlockchainRegistry
    private let moneroNodeManager: MoneroNodeManager
    private let zanoNodeManager: ZanoNodeManager
    private let zcashNodeManager: ZcashNodeManager
    private let thorChainKitManager: ThorChainKitManager
    private let mayaChainKitManager: ThorChainKitManager

    private let adapterDataReadySubject = PassthroughSubject<AdapterData, Never>()
    private var cancellables = Set<AnyCancellable>()

    private let queue = DispatchQueue(label: "\(AppConfig.label).adapter_manager", qos: .userInitiated)
    private let initAdaptersQueue = DispatchQueue(label: "\(AppConfig.label).adapter_manager.init_adapters", qos: .userInitiated)
    private var _adapterData = AdapterData(adapterMap: [:], account: nil)

    init(adapterFactory: AdapterFactory, walletManager: WalletManager, evmBlockchainManager: EvmBlockchainManager,
         tronKitManager: TronKitManager, tonKitManager: TonKitManager, stellarKitManager: StellarKitManager, zanoKitManager: ZanoKitManager, solanaKitManager: SolanaKitManager, xrpKitManager: XrpKitManager, registry: BlockchainRegistry,
         btcBlockchainManager: BtcBlockchainManager, moneroNodeManager: MoneroNodeManager, zanoNodeManager: ZanoNodeManager, zcashNodeManager: ZcashNodeManager, thorChainKitManager: ThorChainKitManager, mayaChainKitManager: ThorChainKitManager)
    {
        self.adapterFactory = adapterFactory
        self.walletManager = walletManager
        self.evmBlockchainManager = evmBlockchainManager
        self.tronKitManager = tronKitManager
        self.tonKitManager = tonKitManager
        self.stellarKitManager = stellarKitManager
        self.zanoKitManager = zanoKitManager
        self.solanaKitManager = solanaKitManager
        self.xrpKitManager = xrpKitManager
        self.registry = registry
        self.moneroNodeManager = moneroNodeManager
        self.zanoNodeManager = zanoNodeManager
        self.zcashNodeManager = zcashNodeManager
        self.thorChainKitManager = thorChainKitManager
        self.mayaChainKitManager = mayaChainKitManager

        walletManager.activeWalletDataUpdatedObservable
            .observeOn(SerialDispatchQueueScheduler(qos: .userInitiated))
            .subscribe(onNext: { [weak self] walletData in
                self?.initAdapters(wallets: walletData.wallets, account: walletData.account)
            })
            .disposed(by: disposeBag)

        for blockchain in evmBlockchainManager.allBlockchains {
            if let manager = try? evmBlockchainManager.evmKitManager(blockchainType: blockchain.type) {
                subscribe(disposeBag, manager.evmKitUpdatedObservable) { [weak self] in self?.handleUpdatedEvmKit(blockchainType: blockchain.type) }
            }
        }
        subscribe(disposeBag, btcBlockchainManager.restoreModeUpdatedObservable) { [weak self] in self?.handleUpdatedRestoreMode(blockchainType: $0) }
        subscribe(disposeBag, moneroNodeManager.nodeObservable) { [weak self] in self?.recreateAdapter(blockchainType: $0) }
        subscribe(disposeBag, zanoNodeManager.nodeObservable) { [weak self] in self?.recreateAdapter(blockchainType: $0) }
        zcashNodeManager.nodeUpdatedPublisher
            .receive(on: DispatchQueue.global(qos: .userInitiated))
            .sink { [weak self] in
                self?.handleZcashEndpointChange(blockchainType: $0)
            }
            .store(in: &cancellables)
        subscribe(disposeBag, thorChainKitManager.kitUpdatedObservable) { [weak self] in self?.recreateAdapter(blockchainType: .thorChain) }
        subscribe(disposeBag, mayaChainKitManager.kitUpdatedObservable) { [weak self] in self?.recreateAdapter(blockchainType: .mayaChain) }
        subscribe(disposeBag, tronKitManager.tronKitUpdatedObservable) { [weak self] in self?.handleUpdatedEvmKit(blockchainType: .tron) }
        subscribe(disposeBag, solanaKitManager.kitStoppedObservable) { [weak self] in self?.recreateAdapter(blockchainType: .solana) }
        subscribe(disposeBag, xrpKitManager.kitStoppedObservable) { [weak self] in self?.recreateAdapter(blockchainType: .xrp) }
        for capability in registry.adapterCapabilities {
            capability.adaptersInvalidated
                .receive(on: DispatchQueue.global(qos: .userInitiated))
                .sink { [weak self] in
                    self?.recreateAdapter(blockchainType: $0)
                }
                .store(in: &cancellables)
        }
    }

    private func initAdapters(wallets: [Wallet], account: Account?) {
        initAdaptersQueue.async {
            self._initAdapters(wallets: wallets, account: account)
        }
    }

    private func _initAdapters(wallets: [Wallet], account: Account?) {
        var newAdapterMap = queue.sync { _adapterData.adapterMap }

        for wallet in wallets {
            guard newAdapterMap[wallet] == nil else {
                continue
            }
            if let adapter = adapterFactory.adapter(wallet: wallet) {
                newAdapterMap[wallet] = adapter
                adapter.start()
            }
        }

        var removedAdapters = [IAdapter]()

        for wallet in Array(newAdapterMap.keys) {
            guard !wallets.contains(wallet), let adapter = newAdapterMap.removeValue(forKey: wallet) else {
                continue
            }

            removedAdapters.append(adapter)
        }

        queue.async {
            let newAdapterData = AdapterData(adapterMap: newAdapterMap, account: account)
            self._adapterData = newAdapterData
            self.adapterDataReadySubject.send(newAdapterData)
        }

        for adapter in removedAdapters {
            adapter.stop()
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

    /// Zcash changes the lightwalletd endpoint in place (synchronizer.restartSync), not by recreating the
    /// adapter over the same local DB (which would report synced from cache). switchTo validates the
    /// server and throws on failure; on failure we revert the stored selection to the endpoint actually
    /// applied so the UI stays in sync with reality.
    private func handleZcashEndpointChange(blockchainType: BlockchainType) {
        guard blockchainType == .zcash else { return }

        let endpoint = ZcashAdapter.endpoint(url: zcashNodeManager.node(blockchainType: .zcash).url)

        let adapters = queue.sync {
            _adapterData.adapterMap.compactMap { wallet, adapter in
                wallet.token.blockchainType == .zcash ? adapter as? ZcashAdapter : nil
            }
        }

        guard !adapters.isEmpty else { return }

        let requestedURL = zcashNodeManager.node(blockchainType: .zcash).url

        Task { [weak self] in
            for adapter in adapters {
                do {
                    try await adapter.switchEndpoint(endpoint)
                } catch {
                    self?.revertZcashSelection(to: adapter, failedURL: requestedURL)
                }
            }
        }
    }

    private func revertZcashSelection(to adapter: ZcashAdapter, failedURL: URL) {
        // revert only while the failed target is still the persisted choice —
        // a newer user selection must not be clobbered by an older failure
        guard zcashNodeManager.node(blockchainType: .zcash).url == failedURL,
              let appliedURL = adapter.currentEndpointURL,
              let node = zcashNodeManager.allNodes(blockchainType: .zcash).first(where: { $0.url == appliedURL })
        else {
            return
        }

        zcashNodeManager.setCurrent(node: node, blockchainType: .zcash)
    }

    private func refreshAdapters(wallets: [Wallet]) {
        guard !wallets.isEmpty else {
            return
        }

        queue.sync {
            for wallet in wallets {
                _adapterData.adapterMap[wallet]?.stop()
                _adapterData.adapterMap[wallet] = nil
            }
        }

        let activeWalletData = walletManager.activeWalletData
        initAdapters(wallets: activeWalletData.wallets, account: activeWalletData.account)
    }
}

extension AdapterManager {
    var adapterData: AdapterData {
        queue.sync { _adapterData }
    }

    var adapterDataReadyPublisher: AnyPublisher<AdapterData, Never> {
        adapterDataReadySubject.eraseToAnyPublisher()
    }

    public func adapter(for wallet: Wallet) -> IAdapter? {
        queue.sync { _adapterData.adapterMap[wallet] }
    }

    /// Re-emits the current adapter data so consumers (e.g. transaction pools) rebuild against
    /// adapters whose internal scope changed without being recreated - such as a Monero
    /// account switch, which requires no kit restart.
    func reloadAdapterData() {
        queue.async {
            self.adapterDataReadySubject.send(self._adapterData)
        }
    }

    public func adapter(for token: Token) -> IAdapter? {
        queue.sync {
            guard let wallet = walletManager.activeWallets.first(where: { $0.token == token }) else {
                return nil
            }

            return _adapterData.adapterMap[wallet]
        }
    }

    public func balanceAdapter(for wallet: Wallet) -> IBalanceAdapter? {
        queue.sync { _adapterData.adapterMap[wallet] as? IBalanceAdapter }
    }

    public func depositAdapter(for wallet: Wallet) -> IDepositAdapter? {
        queue.sync { _adapterData.adapterMap[wallet] as? IDepositAdapter }
    }

    /// Re-runs adapter creation for active wallets that don't have an adapter yet
    /// (e.g. Monero, deferred until the fastest node was resolved).
    func initMissingAdapters() {
        let activeWalletData = walletManager.activeWalletData
        initAdapters(wallets: activeWalletData.wallets, account: activeWalletData.account)
    }

    func recreateAdapter(blockchainType: BlockchainType) {
        Task {
            if blockchainType == .zano {
                self.zanoKitManager.recreateKit()
            }

            self.registry.adapterCapability(for: blockchainType)?.prepareAdapterRecreation(blockchainType: blockchainType)

            let wallets = queue.sync { _adapterData.adapterMap.keys }

            refreshAdapters(wallets: wallets.filter {
                $0.token.blockchain.type == blockchainType
            })
        }
    }

    private var zcashAdapter: ZcashAdapter? {
        queue.sync {
            _adapterData.adapterMap.first { wallet, _ in wallet.token.blockchainType == .zcash }?.value as? ZcashAdapter
        }
    }

    func validateZcashEndpoint(_ url: URL) async throws {
        let endpoint = ZcashAdapter.endpoint(url: url)
        let adapter = zcashAdapter

        guard let adapter else {
            // no live wallet: nothing to switch — validate reachability with the standalone
            // probe instead; the selection is persisted and the next adapter starts on it
            guard await !SDKSynchronizer.pingEndpoints([endpoint]).isEmpty else {
                throw ZcashEndpointValidationError.unavailable
            }
            return
        }

        // a live send no longer refuses the switch: ZcashOperationGuard queues it behind the broadcast
        guard await adapter.isEndpointAvailable(endpoint) else {
            throw ZcashEndpointValidationError.unavailable
        }
    }

    func refresh() {
        DispatchQueue.global(qos: .background).async {
            for blockchain in self.evmBlockchainManager.allBlockchains {
                try? self.evmBlockchainManager.evmKitManager(blockchainType: blockchain.type).evmKitWrapper?.evmKit.refresh()
            }

            for (_, adapter) in self._adapterData.adapterMap {
                adapter.refresh()
            }

            self.tronKitManager.tronKitWrapper?.tronKit.refresh()
            self.tonKitManager.tonKit?.sync()
            self.stellarKitManager.stellarKit?.sync()
            self.zanoKitManager.kit?.refresh()
            self.solanaKitManager.solanaKit?.refresh()

            for capability in self.registry.adapterCapabilities {
                capability.refreshAll()
            }
        }
    }

    func refresh(wallet: Wallet) {
        DispatchQueue.global(qos: .background).async {
            if let capability = self.registry.adapterCapability(for: wallet.token.blockchainType) {
                capability.refresh(wallet: wallet, adapter: self._adapterData.adapterMap[wallet])
            } else if let blockchainType = self.evmBlockchainManager.blockchain(token: wallet.token)?.type {
                try? self.evmBlockchainManager.evmKitManager(blockchainType: blockchainType).evmKitWrapper?.evmKit.refresh()
            } else if wallet.token.blockchainType == .tron {
                self.tronKitManager.tronKitWrapper?.tronKit.refresh()
            } else if wallet.token.blockchainType == .ton {
                self.tonKitManager.tonKit?.sync()
            } else if wallet.token.blockchainType == .stellar {
                self.stellarKitManager.stellarKit?.sync()
            } else if wallet.token.blockchainType == .solana {
                self.solanaKitManager.solanaKit?.refresh()
            } else if wallet.token.blockchainType == .monero {
                (self._adapterData.adapterMap[wallet] as? MoneroAdapter)?.restart()
            } else if wallet.token.blockchainType == .zano {
                self.zanoKitManager.kit?.restart()
            } else {
                self._adapterData.adapterMap[wallet]?.refresh()
            }
        }
    }
}

extension AdapterManager {
    struct AdapterData {
        var adapterMap: [Wallet: IAdapter]
        let account: Account?
    }
}
