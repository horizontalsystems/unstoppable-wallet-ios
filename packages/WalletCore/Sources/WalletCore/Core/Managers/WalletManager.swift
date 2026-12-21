import Combine
import Foundation
import MarketKit
import RxRelay
import RxSwift

public class WalletManager {
    private let accountManager: AccountManager
    private let storage: WalletStorage
    private var cancellables = Set<AnyCancellable>()

    private let activeWalletDataRelay = PublishRelay<WalletData>()
    private let activeWalletDataSubject = PassthroughSubject<WalletData, Never>()

    private let queue = DispatchQueue(label: "\(AppConfig.label).wallet_manager", qos: .userInitiated)

    private let loadQueueKey = DispatchSpecificKey<Void>()
    private let lock = NSLock()
    private var latestLoad = UUID()
    private var generation = UUID()
    private var cachedActiveWalletData = WalletData(wallets: [], account: nil)

    public init(accountManager: AccountManager, storage: WalletStorage) {
        self.accountManager = accountManager
        self.storage = storage
        queue.setSpecific(key: loadQueueKey, value: ())

        accountManager.activeAccountPublisher
            .sink { [weak self] _ in self?.reloadWallets() }
            .store(in: &cancellables)

        accountManager.accountDeletedPublisher
            .sink { [weak self] in self?.handleDelete(account: $0) }
            .store(in: &cancellables)
    }

    private func handleDelete(account: Account) {
        do {
            let accountWallets = try storage.wallets(account: account)
            storage.handle(newWallets: [], deletedWallets: accountWallets)
        } catch {
            // todo
        }
    }

    /// Invalidation and publication run on the lifecycle thread. Never wait for
    /// storage or invoke subscribers while holding the cache lock.
    func suspendWallets() {
        let empty = WalletData(wallets: [], account: nil)
        lock.withLock {
            generation = UUID()
            cachedActiveWalletData = empty
        }
        activeWalletDataRelay.accept(empty)
        activeWalletDataSubject.send(empty)
    }

    var activeGeneration: UUID? {
        PasscodeLockManager.invalidationPending ? nil : lock.withLock { generation }
    }

    private func reloadWallets() {
        guard let current = activeGeneration else { return }
        queue.async { [weak self] in
            guard let self, activeGeneration == current else { return }
            let account = accountManager.activeAccount
            let wallets = account.flatMap { try? self.storage.wallets(account: $0) } ?? []
            let data = WalletData(wallets: wallets, account: account)
            let load = UUID()
            lock.withLock {
                guard self.generation == current else { return }
                self.cachedActiveWalletData = data
                self.latestLoad = load
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, activeGeneration == current, lock.withLock({ self.latestLoad == load }) else { return }
                activeWalletDataRelay.accept(data)
                guard activeGeneration == current, lock.withLock({ self.latestLoad == load }) else { return }
                activeWalletDataSubject.send(data)
            }
        }
    }
}

extension WalletManager {
    public var activeWalletData: WalletData {
        guard !PasscodeLockManager.invalidationPending else { return WalletData(wallets: [], account: nil) }
        // Launch plugins read immediately after preload. Drain earlier loads,
        // never publication callbacks, and allow reads from the loader itself.
        if DispatchQueue.getSpecific(key: loadQueueKey) == nil {
            queue.sync {}
        }
        return lock.withLock { cachedActiveWalletData }
    }

    public var activeWallets: [Wallet] {
        activeWalletData.wallets
    }

    var activeWalletDataUpdatedObservable: Observable<WalletData> {
        activeWalletDataRelay.asObservable()
    }

    var activeWalletDataUpdatedPublisher: AnyPublisher<WalletData, Never> {
        activeWalletDataSubject.eraseToAnyPublisher()
    }

    func preloadWallets() {
        reloadWallets()
    }

    func wallets(account: Account) -> [Wallet] {
        do {
            return try storage.wallets(account: account)
        } catch {
            // todo
            return []
        }
    }

    public func handle(newWallets: [Wallet], deletedWallets: [Wallet]) {
        storage.handle(newWallets: newWallets, deletedWallets: deletedWallets)
        reloadWallets()
    }

    public func save(wallets: [Wallet]) {
        handle(newWallets: wallets, deletedWallets: [])
    }

    public func save(enabledWallets: [EnabledWallet]) {
        storage.handle(newEnabledWallets: enabledWallets)
        reloadWallets()
    }

    func delete(wallets: [Wallet]) {
        handle(newWallets: [], deletedWallets: wallets)
    }

    func clearWallets() throws {
        try storage.clearWallets()
    }
}

public extension WalletManager {
    struct WalletData {
        public let wallets: [Wallet]
        public let account: Account?
    }
}
