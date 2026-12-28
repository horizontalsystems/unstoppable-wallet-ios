import Combine
import Foundation
import HsExtensions

public class AccountManager {
    private let passcodeManager: PasscodeManager
    private let storage: AccountCachedStorage
    private var cancellables = Set<AnyCancellable>()

    private let activeAccountSubject = PassthroughSubject<Account?, Never>()
    private let accountsSubject = PassthroughSubject<[Account], Never>()
    private let accountUpdatedSubject = PassthroughSubject<Account, Never>()
    private let accountDeletedSubject = PassthroughSubject<Account, Never>()

    /// Set by `Core` before any account is saved; `nil` for a manager built without it.
    var publicKeyManager: AccountPublicKeyManager?
    /// Set and `nil` as `publicKeyManager`.
    var pendingSecretRequestStore: PendingSecretRequestStore?

    private(set) var lastCreatedAccount: Account?

    @PostPublished var lostAccountRecords: [AccountRecord]?

    private var batchDepth = 0
    private var hasBatchedEmission = false
    private var pendingDuressLevel: Int?

    /// Compatibility entry point for clients that cannot throw at initialization.
    /// Keep the load error and block writes until storage can be reopened.
    public convenience init(passcodeManager: PasscodeManager, accountStorage: AccountStorage, activeAccountStorage: ActiveAccountStorage) {
        self.init(passcodeManager: passcodeManager, accountStorage: accountStorage, activeAccountStorage: activeAccountStorage, initial: Result { try accountStorage.loadAccounts() })
    }

    init(passcodeManager: PasscodeManager, accountStorage: AccountStorage, activeAccountStorage: ActiveAccountStorage, initial: Result<AccountStorage.LoadResult, Error>) {
        self.passcodeManager = passcodeManager

        storage = AccountCachedStorage(level: Self.accountsLevel(passcodeManager: passcodeManager), accountStorage: accountStorage, activeAccountStorage: activeAccountStorage, initial: initial)

        passcodeManager.$currentPasscodeLevel
            .sink { [weak self] _ in self?.handleLevelChange() }
            .store(in: &cancellables)

        passcodeManager.$isPasscodeUnreadable
            .sink { [weak self] _ in self?.handleLevelChange() }
            .store(in: &cancellables)

        passcodeManager.$isDuressPasscodeSet
            .sink { [weak self] isSet in
                if isSet {
                    self?.pendingDuressLevel = nil
                } else {
                    self?.handleDisableDuress()
                }
            }
            .store(in: &cancellables)
    }

    /// While the PIN is unreadable the level it unlocks is unknown: accounts are filtered at a level no account has,
    /// so none is active and nothing starts behind the closed screen. The real level is applied once the PIN is read
    private static func accountsLevel(passcodeManager: PasscodeManager) -> Int {
        PasscodeLockManager.invalidationPending || passcodeManager.isPasscodeUnreadable ? AccountCachedStorage.noAccountsLevel : passcodeManager.currentPasscodeLevel
    }

    private func handleLevelChange() {
        let level = Self.accountsLevel(passcodeManager: passcodeManager)

        guard storage.level != level else {
            return
        }

        storage.set(level: level)
        emitAccounts()
    }

    /// Sends accounts and the active account, or, inside `batchUpdates`, once when the batch ends
    private func emitAccounts() {
        guard batchDepth == 0 else {
            hasBatchedEmission = true
            return
        }

        accountsSubject.send(accounts)
        activeAccountSubject.send(activeAccount)
    }

    @discardableResult
    private func handleDisableDuress() -> Bool {
        guard !passcodeManager.isPasscodeUnreadable, !passcodeManager.isDuressPasscodeSet else { return false }
        let level = passcodeManager.currentPasscodeLevel
        guard level == storage.level, storage.hasAccounts(above: level) else {
            pendingDuressLevel = nil
            return false
        }
        do {
            try storage.reconcileDuress(level: level, selected: [])
            pendingDuressLevel = nil
            emitAccounts()
            return true
        } catch {
            pendingDuressLevel = level
            return false
        }
    }
}

public extension AccountManager {
    var activeAccountPublisher: AnyPublisher<Account?, Never> {
        activeAccountSubject.eraseToAnyPublisher()
    }

    var accountsPublisher: AnyPublisher<[Account], Never> {
        accountsSubject.eraseToAnyPublisher()
    }

    internal var accountUpdatedPublisher: AnyPublisher<Account, Never> {
        accountUpdatedSubject.eraseToAnyPublisher()
    }

    var accountDeletedPublisher: AnyPublisher<Account, Never> {
        accountDeletedSubject.eraseToAnyPublisher()
    }

    internal var currentLevel: Int {
        passcodeManager.currentPasscodeLevel
    }

    var activeAccount: Account? {
        PasscodeLockManager.invalidationPending ? nil : storage.activeAccount
    }

    func set(activeAccountId: String?) {
        guard storage.activeAccount?.id != activeAccountId else {
            return
        }

        storage.set(activeAccountId: activeAccountId)
        activeAccountSubject.send(activeAccount)
    }

    var allAccounts: [Account] {
        PasscodeLockManager.invalidationPending ? [] : storage.allAccounts
    }

    var accounts: [Account] {
        PasscodeLockManager.invalidationPending ? [] : storage.accounts
    }

    func account(id: String) -> Account? {
        PasscodeLockManager.invalidationPending ? nil : storage.account(id: id)
    }

    func update(account: Account) {
        try? persistUpdate(account: account)
    }

    internal func persistUpdate(account: Account) throws {
        try storage.save(account: account)

        accountsSubject.send(accounts)
        accountUpdatedSubject.send(account)
    }

    func save(account: Account) {
        try? persist(account: account)
    }

    internal func persist(account: Account) throws {
        try save(accounts: [account])
    }

    internal func save(accounts: [Account]) throws {
        let activeChanged = try AccountStorage.withWrite {
            try storage.save(accounts: accounts)
            guard let last = accounts.last, storage.activeAccount?.id != last.id else { return false }
            storage.set(activeAccountId: last.id)
            return true
        }

        // a failure is logged and does not fail the save: the backfill of the next launch tries again
        publicKeyManager?.backfillIfNeeded(accounts: accounts)

        accountsSubject.send(self.accounts)
        if activeChanged {
            activeAccountSubject.send(activeAccount)
        }
    }

    func delete(account: Account) {
        try? remove(account: account)
    }

    internal func remove(account: Account) throws {
        let activeChanged = try AccountStorage.withWrite {
            let wasActive = account == storage.activeAccount
            try storage.delete(account: account)
            publicKeyManager?.remove(accountId: account.id)
            if wasActive {
                storage.set(activeAccountId: storage.accounts.first?.id)
            }
            return wasActive
        }

        pendingSecretRequestStore?.remove(accountId: account.id)

        accountsSubject.send(accounts)
        accountDeletedSubject.send(account)
        if activeChanged {
            activeAccountSubject.send(activeAccount)
        }
    }

    internal func clear() throws {
        let activeChanged = try AccountStorage.withWrite {
            let hadActiveAccount = storage.activeAccount != nil
            try storage.clear()
            // a failure is logged and does not fail the wipe of the accounts: the next launch deletes what is left
            publicKeyManager?.clear()
            storage.set(activeAccountId: nil)
            return hadActiveAccount
        }

        pendingSecretRequestStore?.clear()

        accountsSubject.send(accounts)
        if activeChanged {
            activeAccountSubject.send(activeAccount)
        }
    }

    internal func syncDevicePasscodeState() {
        if PasscodeLockManager.invalidationPending {
            lastCreatedAccount = nil
            lostAccountRecords = nil
            pendingDuressLevel = nil
        }
        handleLevelChange()
        // the accounts are hidden from the backfill of the launch while the invalidation is pending, and here too
        publicKeyManager?.startBackfill(accounts: allAccounts)
    }

    internal func handleLaunch() {
        // records whose secrets are unavailable (device locked) are not lost: they are reloaded by `reloadIfNeeded()`
        if !storage.lostAccountRecords.isEmpty {
            lostAccountRecords = storage.lostAccountRecords
        }
    }

    /// Accounts whose keychain secrets could not be read yet (device locked); they have DB records
    var hasUnavailableAccounts: Bool {
        storage.loadError != nil || !storage.unavailableRecords.isEmpty
    }

    /// Whether any account record is stored: loaded, hidden at the current passcode level, not readable yet or lost
    var hasAccountRecords: Bool {
        storage.loadError != nil || !storage.allRecordIds.isEmpty
    }

    /// Ids of every stored account record: loaded, lost or not readable yet. Cleaners keep data of all of them
    var allRecordIds: [String] {
        storage.allRecordIds
    }

    internal var hasPendingMaintenance: Bool {
        pendingDuressLevel != nil || storage.hasPendingCleanup
    }

    /// Re-reads accounts whose secrets were unavailable. Returns whether anything changed
    @discardableResult
    internal func reloadIfNeeded() -> Bool {
        storage.retryCleanup()
        let recoveringDatabase = storage.loadError != nil
        let result = storage.reloadUnavailable()
        var reconciled = false
        if recoveringDatabase && result != nil || pendingDuressLevel == passcodeManager.currentPasscodeLevel {
            reconciled = handleDisableDuress()
        } else if !passcodeManager.isPasscodeUnreadable {
            pendingDuressLevel = nil
        }
        guard let newlyLost = result else { return reconciled }
        publicKeyManager?.startBackfill(accounts: allAccounts)
        if !reconciled {
            emitAccounts()
        }

        if !PasscodeLockManager.invalidationPending, !newlyLost.isEmpty {
            // records still waiting to be shown stay in the list
            lostAccountRecords = (lostAccountRecords ?? []) + newlyLost
        }

        return true
    }

    /// Removes the lost records the user has been shown; the list becomes `nil` when none remain
    internal func acknowledgeLost(recordIds: Set<String>) {
        guard let lostAccountRecords else {
            return
        }

        let remaining = lostAccountRecords.filter { !recordIds.contains($0.id) }
        self.lostAccountRecords = remaining.isEmpty ? nil : remaining
    }

    /// Runs `body` and sends accounts and the active account at most once, after it, however many changes it made
    internal func batchUpdates(_ body: () -> Void) {
        batchDepth += 1

        do {
            defer { batchDepth -= 1 }
            body()
        }

        if batchDepth == 0, hasBatchedEmission {
            hasBatchedEmission = false
            emitAccounts()
        }
    }

    internal func set(lastCreatedAccount: Account) {
        self.lastCreatedAccount = lastCreatedAccount
    }

    internal func popLastCreatedAccount() -> Account? {
        let account = lastCreatedAccount
        lastCreatedAccount = nil
        return account
    }

    internal func createDuress(passcode: String, accountIds: [String]) throws {
        guard !passcodeManager.isPasscodeUnreadable, !passcodeManager.isDuressPasscodeSet else {
            throw PasscodeManager.PasscodeError.unreadable
        }
        let level = passcodeManager.currentPasscodeLevel
        let selected = Set(accountIds)
        guard selected.isSubset(of: storage.accounts.map(\.id)) else { throw CocoaError(.fileWriteUnknown) }
        try storage.reconcileDuress(level: level, selected: selected)
        do {
            try passcodeManager.set(duressPasscode: passcode)
        } catch {
            handleDisableDuress()
            throw error
        }
        emitAccounts()
    }
}

/// State is read from background queues too (cleaners, adapters), so every field is guarded by `lock`; getters return
/// copies taken under it. Writers enter AccountStorage.withWrite before taking the cache lock.
/// Keychain and database calls always run outside the cache lock.
class AccountCachedStorage {
    /// A level no account has: filters out every account
    static let noAccountsLevel = Int.max

    private let accountStorage: AccountStorage
    private let activeAccountStorage: ActiveAccountStorage
    private let lock = NSLock()

    private var _allAccounts: [String: Account]
    private var _lostAccountRecords: [AccountRecord]
    private var _unavailableRecords: [AccountRecord]

    private var _level: Int
    private var _accounts = [String: Account]()
    private var _activeAccount: Account?

    private var _loadError: Error?
    var loadError: Error? {
        lock.withLock { _loadError }
    }

    var hasPendingCleanup: Bool {
        accountStorage.hasPendingCleanup
    }

    func retryCleanup() {
        accountStorage.retryCleanup()
    }

    init(level: Int, accountStorage: AccountStorage, activeAccountStorage: ActiveAccountStorage, initial: Result<AccountStorage.LoadResult, Error>) {
        _level = level
        self.accountStorage = accountStorage
        self.activeAccountStorage = activeAccountStorage

        switch initial {
        case let .failure(error):
            _loadError = error
            _allAccounts = [:]
            _lostAccountRecords = []
            _unavailableRecords = []
            return
        case let .success(result):
            _loadError = nil

            _allAccounts = result.accounts.reduce(into: [String: Account]()) { $0[$1.id] = $1 }
            _lostAccountRecords = result.lostRecords
            _unavailableRecords = result.unavailableRecords
        }
        syncAccounts()
    }

    private func activeAccountId(level: Int) -> String? {
        level == Self.noAccountsLevel ? nil : activeAccountStorage.activeAccountId(level: level)
    }

    /// Reads the stored active account id outside the lock, then filters under it
    private func syncAccounts() {
        let storedActiveAccountId = activeAccountId(level: level)

        lock.withLock {
            _accounts = _allAccounts.filter { _, account in account.level >= _level }
            _activeAccount = storedActiveAccountId.flatMap { _accounts[$0] } ?? _accounts.first?.value
        }
    }

    var level: Int {
        lock.withLock { _level }
    }

    var allAccounts: [Account] {
        lock.withLock { Array(_allAccounts.values) }
    }

    var lostAccountRecords: [AccountRecord] {
        lock.withLock { _lostAccountRecords }
    }

    var unavailableRecords: [AccountRecord] {
        lock.withLock { _unavailableRecords }
    }

    var allRecordIds: [String] {
        lock.withLock {
            var ids = Set(_allAccounts.keys)
            ids.formUnion(_lostAccountRecords.map(\.id))
            ids.formUnion(_unavailableRecords.map(\.id))
            return Array(ids)
        }
    }

    /// Loads only the records whose secrets were unavailable. Recovered accounts are added without replacing existing
    /// instances, records now found absent move to the lost records. Returns `nil` when nothing changed, otherwise
    /// the records newly found lost
    func reloadUnavailable() -> [AccountRecord]? {
        AccountStorage.withWrite {
            if loadError != nil {
                guard let result = try? accountStorage.loadAccounts() else { return nil }
                let storedId = activeAccountId(level: level)
                lock.withLock {
                    _allAccounts = result.accounts.reduce(into: [:]) { $0[$1.id] = $1 }
                    _accounts = _allAccounts.filter { $0.value.level >= _level }
                    _activeAccount = storedId.flatMap { _accounts[$0] } ?? _accounts.first?.value
                    _lostAccountRecords = result.lostRecords
                    _unavailableRecords = result.unavailableRecords
                    _loadError = nil
                }
                return result.lostRecords
            }

            let records = unavailableRecords

            guard !records.isEmpty else {
                return nil
            }

            let result = accountStorage.loadAccounts(records: records)

            guard result.unavailableRecords.count != records.count else {
                return nil
            }

            let newlyLost: [AccountRecord] = lock.withLock {
                // a record deleted or saved while the keychain was read is no longer pending: leave it as it is now
                let pendingIds = Set(_unavailableRecords.map(\.id))

                for account in result.accounts where pendingIds.contains(account.id) && _allAccounts[account.id] == nil {
                    _allAccounts[account.id] = account
                }

                let newlyLost = result.lostRecords.filter { pendingIds.contains($0.id) }
                let stillUnavailableIds = Set(result.unavailableRecords.map(\.id))

                _lostAccountRecords.append(contentsOf: newlyLost)
                _unavailableRecords.removeAll { !stillUnavailableIds.contains($0.id) }

                return newlyLost
            }

            syncAccounts()

            return newlyLost
        }
    }

    var accounts: [Account] {
        lock.withLock { Array(_accounts.values) }
    }

    var activeAccount: Account? {
        lock.withLock { _activeAccount }
    }

    func set(level: Int) {
        AccountStorage.withWrite {
            lock.withLock { _level = level }
            syncAccounts()
        }
    }

    func account(id: String) -> Account? {
        lock.withLock { _allAccounts[id] }
    }

    func set(activeAccountId: String?) {
        AccountStorage.withWrite {
            guard loadError == nil else { return }
            let level = level

            if level != Self.noAccountsLevel {
                activeAccountStorage.save(activeAccountId: activeAccountId, level: level)
            }

            lock.withLock {
                _activeAccount = activeAccountId.flatMap { _accounts[$0] }
            }
        }
    }

    func hasAccounts(above level: Int) -> Bool {
        lock.withLock {
            _allAccounts.values.contains { $0.level > level } ||
                _lostAccountRecords.contains { $0.level > level } ||
                _unavailableRecords.contains { $0.level > level }
        }
    }

    func reconcileDuress(level: Int, selected: Set<String>) throws {
        try AccountStorage.withWrite {
            if let loadError {
                throw loadError
            }
            let records = try accountStorage.reconcileDuress(level: level, selected: selected)
            let byId = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            lock.withLock {
                for account in _allAccounts.values {
                    if let record = byId[account.id] {
                        account.level = record.level
                    }
                }
                _unavailableRecords = _unavailableRecords.compactMap { byId[$0.id] }
                _lostAccountRecords = _lostAccountRecords.compactMap { byId[$0.id] }
                _accounts = _allAccounts.filter { $0.value.level >= _level }
                _activeAccount = _activeAccount.flatMap { _accounts[$0.id] }
            }
        }
    }

    func save(account: Account) throws {
        try save(accounts: [account])
    }

    func save(accounts: [Account]) throws {
        try AccountStorage.withWrite {
            if let loadError {
                throw loadError
            }
            try accountStorage.save(accounts: accounts)
            lock.withLock {
                for account in accounts {
                    _allAccounts[account.id] = account
                    if _activeAccount?.id == account.id {
                        _activeAccount = account.level >= _level ? account : nil
                    }
                    removeRecords(id: account.id)

                    if account.level >= _level {
                        _accounts[account.id] = account
                    } else {
                        _accounts.removeValue(forKey: account.id)
                    }
                }
            }
        }
    }

    func delete(account: Account) throws {
        try AccountStorage.withWrite {
            if let loadError {
                throw loadError
            }
            try accountStorage.delete(account: account)

            lock.withLock {
                _allAccounts.removeValue(forKey: account.id)
                _accounts.removeValue(forKey: account.id)
                if _activeAccount?.id == account.id {
                    _activeAccount = nil
                }
                removeRecords(id: account.id)
            }
        }
    }

    func delete(accountId: String) throws {
        try AccountStorage.withWrite {
            if let loadError {
                throw loadError
            }
            try accountStorage.delete(accountId: accountId)

            lock.withLock {
                _allAccounts.removeValue(forKey: accountId)
                _accounts.removeValue(forKey: accountId)
                if _activeAccount?.id == accountId {
                    _activeAccount = nil
                }
                removeRecords(id: accountId)
            }
        }
    }

    func clear() throws {
        try AccountStorage.withWrite {
            if let loadError {
                throw loadError
            }
            try accountStorage.clear()

            lock.withLock {
                _allAccounts = [:]
                _accounts = [:]
                _activeAccount = nil
                _lostAccountRecords = []
                _unavailableRecords = []
            }
        }
    }

    /// Call with `lock` held
    private func removeRecords(id: String) {
        _lostAccountRecords.removeAll { $0.id == id }
        _unavailableRecords.removeAll { $0.id == id }
    }
}
