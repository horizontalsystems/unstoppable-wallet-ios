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
    private var accountId: String?
    weak var adapterManager: AdapterManager?
    private var cachedActiveWalletData = WalletData(wallets: [], account: nil)

    public init(accountManager: AccountManager, storage: WalletStorage) {
        self.accountManager = accountManager
        self.storage = storage
        accountId = accountManager.activeAccount?.id
        queue.setSpecific(key: loadQueueKey, value: ())

        accountManager.activeAccountPublisher
            .sink { [weak self] _ in self?.handleAccountChange() }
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

    private func handleAccountChange() {
        guard !PasscodeLockManager.invalidationPending else { return }
        let id = accountManager.activeAccount?.id
        if lock.withLock({ accountId != id }) {
            invalidateWallets(accountId: id)
        }
        reloadWallets()
    }

    /// Detach immediately. Adapter teardown runs behind any outstanding lifecycle
    /// calls and only then allows the device-passcode wipe to proceed.
    func invalidateWallets(accountId: String?, drained: (() -> Void)? = nil) {
        let empty = WalletData(wallets: [], account: nil)
        let current = UUID()
        lock.withLock {
            self.accountId = accountId
            generation = current
            cachedActiveWalletData = empty
        }
        let manager = adapterManager
        manager?.detachAdapters(drained: drained)
        if lock.withLock({ generation == current }) {
            activeWalletDataRelay.accept(empty)
        }
        if lock.withLock({ generation == current }) {
            activeWalletDataSubject.send(empty)
        }
        // Core checks the device passcode before constructing AdapterManager.
        if manager == nil {
            drained?()
        }
    }

    var activeGeneration: UUID? {
        guard !PasscodeLockManager.invalidationPending else { return nil }
        let id = accountManager.activeAccount?.id
        return lock.withLock { accountId == id ? generation : nil }
    }

    func isCurrent(account: Account?, generation: UUID) -> Bool {
        account?.id == accountManager.activeAccount?.id && activeGeneration == generation
    }

    private func reloadWallets() {
        guard let current = activeGeneration else { return }
        queue.async { [weak self] in
            guard let self, activeGeneration == current else { return }
            let account = accountManager.activeAccount
            let wallets: [Wallet]
            if let account {
                if let stored = try? storage.wallets(account: account) {
                    wallets = stored
                } else if lock.withLock({ self.cachedActiveWalletData.account?.id == account.id }) {
                    // a failed read keeps the wallets this account already shows
                    return
                } else {
                    wallets = []
                }
            } else {
                wallets = []
            }
            let data = WalletData(wallets: wallets, account: account)
            let load = UUID()
            lock.withLock {
                guard self.generation == current, self.accountId == account?.id else { return }
                self.cachedActiveWalletData = data
                self.latestLoad = load
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, isCurrent(account: account, generation: current), lock.withLock({ self.latestLoad == load }) else { return }
                activeWalletDataRelay.accept(data)
                guard isCurrent(account: account, generation: current), lock.withLock({ self.latestLoad == load }) else { return }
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
        let data = lock.withLock { cachedActiveWalletData }
        guard data.account?.id == accountManager.activeAccount?.id else { return WalletData(wallets: [], account: nil) }
        return data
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

    /// Unlike `wallets(account:)`, a failed read is an error and not an account without wallets
    func readWallets(account: Account) throws -> [Wallet] {
        try storage.wallets(account: account)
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
