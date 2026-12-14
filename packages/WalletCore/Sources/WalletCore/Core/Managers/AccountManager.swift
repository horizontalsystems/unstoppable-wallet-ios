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

    private(set) var lastCreatedAccount: Account?

    @PostPublished var lostAccountRecords: [AccountRecord]?

    private var batchDepth = 0
    private var hasBatchedEmission = false

    public init(passcodeManager: PasscodeManager, accountStorage: AccountStorage, activeAccountStorage: ActiveAccountStorage) {
        self.passcodeManager = passcodeManager

        storage = AccountCachedStorage(level: Self.accountsLevel(passcodeManager: passcodeManager), accountStorage: accountStorage, activeAccountStorage: activeAccountStorage)

        passcodeManager.$currentPasscodeLevel
            .sink { [weak self] _ in self?.handleLevelChange() }
            .store(in: &cancellables)

        passcodeManager.$isPasscodeUnreadable
            .sink { [weak self] _ in self?.handleLevelChange() }
            .store(in: &cancellables)

        passcodeManager.$isDuressPasscodeSet
            .sink { [weak self] isSet in
                if !isSet {
                    self?.handleDisableDuress()
                }
            }
            .store(in: &cancellables)
    }

    /// While the PIN is unreadable the level it unlocks is unknown: accounts are filtered at a level no account has,
    /// so none is active and nothing starts behind the closed screen. The real level is applied once the PIN is read
    private static func accountsLevel(passcodeManager: PasscodeManager) -> Int {
        passcodeManager.isPasscodeUnreadable ? AccountCachedStorage.noAccountsLevel : passcodeManager.currentPasscodeLevel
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

        accountsSubject.send(storage.accounts)
        activeAccountSubject.send(storage.activeAccount)
    }

    private func handleDisableDuress() {
        // an unreadable PIN reports no duress passcode: that must not move duress accounts to the current level
        guard !passcodeManager.isPasscodeUnreadable else {
            return
        }

        let currentLevel = passcodeManager.currentPasscodeLevel

        for account in storage.accounts {
            if account.level > currentLevel {
                account.level = currentLevel
                storage.save(account: account)
            }
        }

        accountsSubject.send(storage.accounts)
    }
}

extension AccountManager {
    public var activeAccountPublisher: AnyPublisher<Account?, Never> {
        activeAccountSubject.eraseToAnyPublisher()
    }

    public var accountsPublisher: AnyPublisher<[Account], Never> {
        accountsSubject.eraseToAnyPublisher()
    }

    var accountUpdatedPublisher: AnyPublisher<Account, Never> {
        accountUpdatedSubject.eraseToAnyPublisher()
    }

    public var accountDeletedPublisher: AnyPublisher<Account, Never> {
        accountDeletedSubject.eraseToAnyPublisher()
    }

    var currentLevel: Int {
        passcodeManager.currentPasscodeLevel
    }

    public var activeAccount: Account? {
        storage.activeAccount
    }

    public func set(activeAccountId: String?) {
        guard storage.activeAccount?.id != activeAccountId else {
            return
        }

        storage.set(activeAccountId: activeAccountId)
        activeAccountSubject.send(storage.activeAccount)
    }

    public var allAccounts: [Account] {
        storage.allAccounts
    }

    public var accounts: [Account] {
        storage.accounts
    }

    public func account(id: String) -> Account? {
        storage.account(id: id)
    }

    public func update(account: Account) {
        storage.save(account: account)

        accountsSubject.send(storage.accounts)
        accountUpdatedSubject.send(account)
    }

    public func save(account: Account) {
        storage.save(account: account)

        accountsSubject.send(storage.accounts)

        set(activeAccountId: account.id)
    }

    func save(accounts: [Account]) {
        for account in accounts {
            storage.save(account: account)
        }

        accountsSubject.send(storage.accounts)
        if let first = accounts.first {
            set(activeAccountId: first.id)
        }
    }

    public func delete(account: Account) {
        storage.delete(account: account)

        accountsSubject.send(storage.accounts)
        accountDeletedSubject.send(account)

        if account == storage.activeAccount {
            set(activeAccountId: storage.accounts.first?.id)
        }
    }

    func clear() {
        storage.clear()

        accountsSubject.send(storage.accounts)

        set(activeAccountId: nil)
    }

    func handleLaunch() {
        // records whose secrets are unavailable (device locked) are not lost: they are reloaded by `reloadIfNeeded()`
        if !storage.lostAccountRecords.isEmpty {
            lostAccountRecords = storage.lostAccountRecords
        }
    }

    /// Accounts whose keychain secrets could not be read yet (device locked); they have DB records
    public var hasUnavailableAccounts: Bool {
        !storage.unavailableRecords.isEmpty
    }

    /// Whether any account record is stored: loaded, hidden at the current passcode level, not readable yet or lost
    public var hasAccountRecords: Bool {
        !storage.allRecordIds.isEmpty
    }

    /// Ids of every stored account record: loaded, lost or not readable yet. Cleaners keep data of all of them
    var allRecordIds: [String] {
        storage.allRecordIds
    }

    /// Re-reads accounts whose secrets were unavailable. Returns whether anything changed
    @discardableResult
    func reloadIfNeeded() -> Bool {
        guard let newlyLost = storage.reloadUnavailable() else {
            return false
        }

        emitAccounts()

        if !newlyLost.isEmpty {
            // records still waiting to be shown stay in the list
            lostAccountRecords = (lostAccountRecords ?? []) + newlyLost
        }

        return true
    }

    /// Removes the lost records the user has been shown; the list becomes `nil` when none remain
    func acknowledgeLost(recordIds: Set<String>) {
        guard let lostAccountRecords else {
            return
        }

        let remaining = lostAccountRecords.filter { !recordIds.contains($0.id) }
        self.lostAccountRecords = remaining.isEmpty ? nil : remaining
    }

    /// Runs `body` and sends accounts and the active account at most once, after it, however many changes it made
    func batchUpdates(_ body: () -> Void) {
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

    func set(lastCreatedAccount: Account) {
        self.lastCreatedAccount = lastCreatedAccount
    }

    func popLastCreatedAccount() -> Account? {
        let account = lastCreatedAccount
        lastCreatedAccount = nil
        return account
    }

    func setDuress(accountIds: [String]) {
        let currentLevel = passcodeManager.currentPasscodeLevel

        for account in storage.accounts {
            if accountIds.contains(account.id) {
                account.level = currentLevel + 1
                storage.save(account: account)
            }
        }

        accountsSubject.send(storage.accounts)
    }
}

/// State is read from background queues too (cleaners, adapters), so every field is guarded by `lock`; getters return
/// copies taken under it. Mutations come from the main thread. Keychain and database calls run outside the lock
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

    init(level: Int, accountStorage: AccountStorage, activeAccountStorage: ActiveAccountStorage) {
        _level = level
        self.accountStorage = accountStorage
        self.activeAccountStorage = activeAccountStorage

        let result = accountStorage.loadAccounts()

        _allAccounts = result.accounts.reduce(into: [String: Account]()) { $0[$1.id] = $1 }
        _lostAccountRecords = result.lostRecords
        _unavailableRecords = result.unavailableRecords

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

    var accounts: [Account] {
        lock.withLock { Array(_accounts.values) }
    }

    var activeAccount: Account? {
        lock.withLock { _activeAccount }
    }

    func set(level: Int) {
        lock.withLock { _level = level }
        syncAccounts()
    }

    func account(id: String) -> Account? {
        lock.withLock { _allAccounts[id] }
    }

    func set(activeAccountId: String?) {
        let level = level

        if level != Self.noAccountsLevel {
            activeAccountStorage.save(activeAccountId: activeAccountId, level: level)
        }

        lock.withLock {
            _activeAccount = activeAccountId.flatMap { _accounts[$0] }
        }
    }

    func save(account: Account) {
        accountStorage.save(account: account)

        lock.withLock {
            _allAccounts[account.id] = account
            removeRecords(id: account.id)

            if account.level >= _level {
                _accounts[account.id] = account
            } else {
                _accounts.removeValue(forKey: account.id)
            }
        }
    }

    func delete(account: Account) {
        accountStorage.delete(account: account)

        lock.withLock {
            _allAccounts.removeValue(forKey: account.id)
            _accounts.removeValue(forKey: account.id)
            removeRecords(id: account.id)
        }
    }

    func delete(accountId: String) {
        accountStorage.delete(accountId: accountId)

        lock.withLock {
            _allAccounts.removeValue(forKey: accountId)
            _accounts.removeValue(forKey: accountId)
            removeRecords(id: accountId)
        }
    }

    func clear() {
        accountStorage.clear()

        lock.withLock {
            _allAccounts = [:]
            _accounts = [:]
            _lostAccountRecords = []
            _unavailableRecords = []
        }
    }

    /// Call with `lock` held
    private func removeRecords(id: String) {
        _lostAccountRecords.removeAll { $0.id == id }
        _unavailableRecords.removeAll { $0.id == id }
    }
}
