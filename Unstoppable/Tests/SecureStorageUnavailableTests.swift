import Combine
import Foundation
import GRDB
import HsToolKit
import KeychainAccess
import Testing
@testable import WalletCore

/// A keychain that cannot be read (device locked) is never taken for an empty one: nothing is overwritten or reported
/// lost, the app stays closed while the PIN or its counters are unknown, and everything comes back once readable.
@Suite(.serialized)
@MainActor
struct SecureStorageUnavailableTests {
    private static let pinKey = "pin_keychain_key"
    private static let attemptsKey = "unlock_attempts_keychain_key"
    private static let unlockUptimeKey = "unlock_uptime_keychain_key"
    private static let lastKnownUptimeKey = "last_known_uptime_keychain_key"
    private static let lockoutKeys = [attemptsKey, unlockUptimeKey, lastKnownUptimeKey]

    // MARK: accounts

    @Test func pendingAccountIsNotLostAndDbRowsStay() throws {
        try Self.withPreservedDefaults {
            let env = try Env()
            let mnemonic = Self.mnemonicAccount()
            let ton = Self.account(id: "ton-watch", type: .tonAddress(address: "UQBX6Lp8tSWeWAsdmYLy6jcB3H3y6BVXrRwKSwBdwiaxeA8x"))
            try env.accountStorage.save(account: mnemonic)
            try env.accountStorage.save(account: ton)

            env.backend.readError = KeychainAccess.Status.interactionNotAllowed

            let result = try env.accountStorage.loadAccounts()
            #expect(result.unavailableRecords.map(\.id) == [mnemonic.id])
            #expect(result.lostRecords.isEmpty)
            #expect(result.accounts.map(\.id) == [ton.id])

            let accountManager = try env.accountManager(passcodeManager: env.passcodeManager())
            #expect(accountManager.hasUnavailableAccounts)
            #expect(accountManager.hasAccountRecords)
            #expect(Set(accountManager.allRecordIds) == [mnemonic.id, ton.id])
            #expect(accountManager.allAccounts.map(\.id) == [ton.id])

            accountManager.handleLaunch()
            #expect(accountManager.lostAccountRecords == nil)
            #expect(try Set(env.recordStorage.all().map(\.id)) == [mnemonic.id, ton.id])
        }
    }

    @Test func recoveredAccountsArePublishedOnce() throws {
        try Self.withPreservedDefaults {
            let env = try Env()
            let mnemonic = Self.mnemonicAccount()
            try env.accountStorage.save(account: mnemonic)
            try env.backend.set("1234", key: Self.pinKey)

            env.backend.keyReadErrors["mnemonic_\(mnemonic.id)_words"] = KeychainAccess.Status.interactionNotAllowed

            let accountManager = try env.accountManager(passcodeManager: env.passcodeManager())
            accountManager.handleLaunch()
            #expect(accountManager.accounts.isEmpty)

            var accountsEmissions = [[Account]]()
            var activeEmissions = [Account?]()
            var cancellables = Set<AnyCancellable>()
            accountManager.accountsPublisher.sink { accountsEmissions.append($0) }.store(in: &cancellables)
            accountManager.activeAccountPublisher.sink { activeEmissions.append($0) }.store(in: &cancellables)

            #expect(!accountManager.reloadIfNeeded()) // still locked: nothing changes, nothing is published
            #expect(accountsEmissions.isEmpty)

            env.backend.keyReadErrors = [:]

            #expect(accountManager.reloadIfNeeded())
            #expect(accountsEmissions.map { $0.map(\.id) } == [[mnemonic.id]])
            #expect(activeEmissions.map { $0?.id } == [mnemonic.id])
            #expect(accountManager.lostAccountRecords == nil)
            #expect(!accountManager.hasUnavailableAccounts)
            #expect(accountManager.activeAccount?.type == mnemonic.type)
        }
    }

    @Test func acknowledgingShownLostRecordsKeepsTheRest() throws {
        try Self.withPreservedDefaults {
            let env = try Env()
            let accountManager = try env.accountManager(passcodeManager: env.passcodeManager())
            let records = ["a", "b", "c"].map { Self.lostRecord(id: $0) }
            accountManager.lostAccountRecords = records

            accountManager.acknowledgeLost(recordIds: ["a", "c"])
            #expect(accountManager.lostAccountRecords?.map(\.id) == ["b"])

            accountManager.acknowledgeLost(recordIds: ["b"])
            #expect(accountManager.lostAccountRecords == nil)
        }
    }

    // MARK: PIN

    @Test(arguments: [true, false])
    func pendingPinIsKeptAndRestored(unavailable: Bool) throws {
        try Self.withPreservedDefaults {
            let env = try Env()
            try env.backend.set("1111|2222", key: Self.pinKey)
            env.backend.keyReadErrors[Self.pinKey] = unavailable ? KeychainAccess.Status.interactionNotAllowed : KeychainAccess.Status.authFailed

            let biometryManager = BiometryManager(userDefaultsStorage: UserDefaultsStorage())
            biometryManager.biometryEnabledType = .on

            let passcodeManager = PasscodeManager(biometryManager: biometryManager, keychainStorage: env.keychain)

            #expect(passcodeManager.isPasscodeUnreadable)
            #expect(passcodeManager.isPasscodeUnavailable == unavailable)
            #expect(!passcodeManager.isPasscodeSet)
            #expect(biometryManager.biometryEnabledType == .on)

            #expect(throws: PasscodeManager.PasscodeError.self) { try passcodeManager.set(passcode: "9999") }
            #expect(throws: PasscodeManager.PasscodeError.self) { try passcodeManager.removePasscode() }
            #expect(throws: PasscodeManager.PasscodeError.self) { try passcodeManager.set(duressPasscode: "9999") }
            #expect(throws: PasscodeManager.PasscodeError.self) { try passcodeManager.removeDuressPasscode() }
            #expect(env.backend.storedString(Self.pinKey) == "1111|2222")

            #expect(!passcodeManager.reloadIfNeeded())

            env.backend.keyReadErrors = [:]

            #expect(passcodeManager.reloadIfNeeded())
            #expect(!passcodeManager.isPasscodeUnreadable)
            #expect(passcodeManager.isPasscodeSet)
            #expect(passcodeManager.currentPasscodeLevel == 1)
            #expect(passcodeManager.isValid(passcode: "2222"))
            #expect(passcodeManager.has(passcode: "1111"))
            #expect(biometryManager.biometryEnabledType == .on)
        }
    }

    @Test(arguments: [true, false])
    func lockManagerStaysLockedWhilePinPending(pinSet: Bool) throws {
        try Self.withPreservedDefaults {
            let env = try Env()
            if pinSet {
                try env.backend.set("1234", key: Self.pinKey)
            }
            env.backend.keyReadErrors[Self.pinKey] = KeychainAccess.Status.interactionNotAllowed

            let passcodeManager = env.passcodeManager()
            let lockoutManager = LockoutManager(keychainStorage: env.keychain)
            let lockManager = env.lockManager(passcodeManager: passcodeManager, lockoutManager: lockoutManager)

            #expect(lockManager.isSecureStateUnreadable)
            #expect(lockManager.isLocked)

            env.backend.keyReadErrors = [:]
            passcodeManager.reloadIfNeeded()
            lockManager.syncSecureState()
            lockManager.handleSecureStorageRestored()

            #expect(!lockManager.isSecureStateUnreadable)
            #expect(lockManager.isLocked == pinSet)
        }
    }

    // MARK: lockout counters

    @Test func unreadableCountersWithPinKeepAppClosedAndAreNotOverwritten() throws {
        try Self.withPreservedDefaults {
            let env = try Env()
            try env.backend.set("1234", key: Self.pinKey)
            try env.backend.set("2", key: Self.attemptsKey)
            for key in Self.lockoutKeys {
                env.backend.keyReadErrors[key] = KeychainAccess.Status.interactionNotAllowed
            }
            env.backend.clearWrites()

            let passcodeManager = env.passcodeManager()
            let lockoutManager = LockoutManager(keychainStorage: env.keychain)
            let lockManager = env.lockManager(passcodeManager: passcodeManager, lockoutManager: lockoutManager)

            #expect(lockoutManager.isLockoutUnreadable)
            #expect(lockManager.isSecureStateUnreadable)
            #expect(lockManager.isLocked)

            lockoutManager.didFailUnlock()
            lockoutManager.didUnlock()
            lockoutManager.syncState()

            #expect(env.backend.writtenKeys.isEmpty)
            #expect(env.backend.storedString(Self.attemptsKey) == "2")

            env.backend.keyReadErrors = [:]

            #expect(lockoutManager.reloadIfNeeded())
            lockManager.syncSecureState()
            #expect(!lockManager.isSecureStateUnreadable)
            lockManager.handleSecureStorageRestored()
            #expect(lockManager.isLocked)

            guard case let .unlocked(attemptsLeft, _) = lockoutManager.lockoutState else {
                Issue.record("expected unlocked lockout state, got \(lockoutManager.lockoutState)")
                return
            }
            #expect(attemptsLeft == 3)
        }
    }

    @Test func storedLockoutTimeIsUsedAfterReload() throws {
        try Self.withPreservedDefaults {
            let env = try Env()
            let uptime = ProcessInfo.processInfo.systemUptime
            try env.backend.set("5", key: Self.attemptsKey)
            try env.backend.set((uptime + 600).description, key: Self.unlockUptimeKey)
            try env.backend.set(uptime.description, key: Self.lastKnownUptimeKey)
            env.backend.readError = KeychainAccess.Status.interactionNotAllowed

            let lockoutManager = LockoutManager(keychainStorage: env.keychain)
            #expect(lockoutManager.isLockoutUnreadable)
            #expect(!lockoutManager.lockoutState.isLocked)

            env.backend.readError = nil

            #expect(lockoutManager.reloadIfNeeded())
            #expect(lockoutManager.lockoutState.isLocked)
        }
    }

    @Test func unreadableCountersWithoutPinDoNotCloseApp() throws {
        try Self.withPreservedDefaults {
            let env = try Env()
            for key in Self.lockoutKeys {
                env.backend.keyReadErrors[key] = KeychainAccess.Status.interactionNotAllowed
            }

            let passcodeManager = env.passcodeManager()
            let lockoutManager = LockoutManager(keychainStorage: env.keychain)
            let lockManager = env.lockManager(passcodeManager: passcodeManager, lockoutManager: lockoutManager)

            #expect(lockoutManager.isLockoutUnreadable)
            #expect(!passcodeManager.isPasscodeUnreadable)
            #expect(!lockManager.isSecureStateUnreadable)
            #expect(!lockManager.isLocked)
        }
    }

    @Test func firstPinResetsUnreadableCounters() throws {
        try Self.withPreservedDefaults {
            let env = try Env()
            try env.backend.set("4", key: Self.attemptsKey)
            for key in Self.lockoutKeys {
                env.backend.keyReadErrors[key] = KeychainAccess.Status.authFailed
            }

            let passcodeManager = env.passcodeManager()
            let lockoutManager = LockoutManager(keychainStorage: env.keychain)
            passcodeManager.willSetFirstPasscode = { try lockoutManager.resetIfUnreadable() } // as wired in Core
            let lockManager = env.lockManager(passcodeManager: passcodeManager, lockoutManager: lockoutManager)

            try passcodeManager.set(passcode: "1234")

            #expect(!lockoutManager.isLockoutUnreadable)
            #expect(env.backend.storedString(Self.attemptsKey) == "0")
            #expect(Set(env.backend.writtenKeys).isSuperset(of: Self.lockoutKeys))
            #expect(passcodeManager.isPasscodeSet)
            #expect(!lockManager.isSecureStateUnreadable)
        }
    }

    @Test func firstPinIsNotSavedWhenCountersCannotBeReset() throws {
        try Self.withPreservedDefaults {
            let env = try Env()
            for key in Self.lockoutKeys {
                env.backend.keyReadErrors[key] = KeychainAccess.Status.authFailed
            }

            let passcodeManager = env.passcodeManager()
            let lockoutManager = LockoutManager(keychainStorage: env.keychain)
            passcodeManager.willSetFirstPasscode = { try lockoutManager.resetIfUnreadable() }
            // only the counters cannot be written: the PIN itself could be, so it is the hook's error that stops it
            for key in Self.lockoutKeys {
                env.backend.keyWriteErrors[key] = KeychainAccess.Status.authFailed
            }

            #expect(throws: (any Error).self) { try passcodeManager.set(passcode: "1234") }
            #expect(!passcodeManager.isPasscodeSet)
            #expect(lockoutManager.isLockoutUnreadable)
            #expect(env.backend.storedString(Self.pinKey) == nil)
            #expect(!env.backend.writtenKeys.contains(Self.pinKey))
        }
    }

    // MARK: first-launch keychain wipe

    @Test func firstLaunchWithAccountRecordsDoesNotWipe() throws {
        try Self.withPreservedDefaults {
            UserDefaults.standard.removeObject(forKey: Self.didLaunchOnceKey)
            let env = try Env()
            try env.backend.set("secret", key: "mnemonic_a_words")

            let keychainManager = KeychainManager(storage: env.keychain, userDefaultsStorage: UserDefaultsStorage(), hasAccountRecords: { true })
            keychainManager.handleLaunch()

            #expect(env.backend.removeAllCount == 0)
            #expect(env.backend.storedString("mnemonic_a_words") == "secret")
            #expect(UserDefaults.standard.bool(forKey: Self.didLaunchOnceKey))
        }
    }

    @Test func failedFirstLaunchWipeIsRetried() throws {
        try Self.withPreservedDefaults {
            UserDefaults.standard.removeObject(forKey: Self.didLaunchOnceKey)
            let env = try Env()
            env.backend.removeAllError = KeychainAccess.Status.interactionNotAllowed

            let keychainManager = KeychainManager(storage: env.keychain, userDefaultsStorage: UserDefaultsStorage(), hasAccountRecords: { false })
            keychainManager.handleLaunch()

            #expect(keychainManager.isClearPending)
            #expect(UserDefaults.standard.object(forKey: Self.didLaunchOnceKey) == nil)

            env.backend.removeAllError = nil
            keychainManager.retryIfNeeded()

            #expect(!keychainManager.isClearPending)
            #expect(env.backend.removeAllCount == 1)
            #expect(UserDefaults.standard.bool(forKey: Self.didLaunchOnceKey))
        }
    }

    @Test func deferredWipeIsGivenUpWhenAccountRecordsAppeared() throws {
        try Self.withPreservedDefaults {
            UserDefaults.standard.removeObject(forKey: Self.didLaunchOnceKey)
            let env = try Env()
            try env.backend.set("secret", key: "mnemonic_a_words")
            env.backend.removeAllError = KeychainAccess.Status.interactionNotAllowed
            var hasRecords = false

            let keychainManager = env.keychainManager(hasAccountRecords: { hasRecords })
            keychainManager.handleLaunch()
            #expect(keychainManager.isClearPending)

            env.backend.removeAllError = nil
            hasRecords = true
            keychainManager.retryIfNeeded()

            #expect(!keychainManager.isClearPending)
            #expect(env.backend.removeAllCount == 0)
            #expect(env.backend.storedString("mnemonic_a_words") == "secret")
            #expect(UserDefaults.standard.bool(forKey: Self.didLaunchOnceKey))
        }
    }

    @Test func otherWipeFailureIsNotPendingAndMarksLaunched() throws {
        try Self.withPreservedDefaults {
            UserDefaults.standard.removeObject(forKey: Self.didLaunchOnceKey)
            let env = try Env()
            env.backend.removeAllError = KeychainAccess.Status.authFailed

            let keychainManager = env.keychainManager(hasAccountRecords: { false })
            keychainManager.handleLaunch()

            #expect(!keychainManager.isClearPending)
            #expect(UserDefaults.standard.bool(forKey: Self.didLaunchOnceKey))
        }
    }

    @Test func appStaysClosedWhileWipeIsPending() throws {
        try Self.withPreservedDefaults {
            UserDefaults.standard.removeObject(forKey: Self.didLaunchOnceKey)
            let env = try Env()
            env.backend.removeAllError = KeychainAccess.Status.interactionNotAllowed

            let passcodeManager = env.passcodeManager()
            let lockoutManager = LockoutManager(keychainStorage: env.keychain)
            let keychainManager = env.keychainManager(hasAccountRecords: { false })
            let lockManager = env.lockManager(passcodeManager: passcodeManager, lockoutManager: lockoutManager, keychainManager: keychainManager)
            #expect(!lockManager.isLocked)

            keychainManager.handleLaunch()

            #expect(lockManager.isSecureStateUnreadable)
            #expect(lockManager.isLocked)

            env.backend.removeAllError = nil
            keychainManager.retryIfNeeded()

            #expect(!lockManager.isSecureStateUnreadable)
        }
    }

    @Test func previousInstallPinIsDroppedAfterWipe() throws {
        try Self.withPreservedDefaults {
            UserDefaults.standard.removeObject(forKey: Self.didLaunchOnceKey)
            let env = try Env()
            try env.backend.set("1234", key: Self.pinKey)
            try env.backend.set("3", key: Self.attemptsKey)

            let passcodeManager = env.passcodeManager()
            let lockoutManager = LockoutManager(keychainStorage: env.keychain)
            let keychainManager = env.keychainManager(hasAccountRecords: { false })
            let lockManager = env.lockManager(passcodeManager: passcodeManager, lockoutManager: lockoutManager, keychainManager: keychainManager)
            keychainManager.onCleared = { // as wired in Core
                passcodeManager.reloadAfterKeychainClear()
                lockoutManager.reloadAfterKeychainClear()
                lockManager.handleKeychainCleared()
            }
            #expect(passcodeManager.isPasscodeSet)
            #expect(lockManager.isLocked)

            keychainManager.handleLaunch()

            #expect(env.backend.removeAllCount == 1)
            #expect(!passcodeManager.isPasscodeSet)
            #expect(!lockManager.isLocked)
            guard case let .unlocked(attemptsLeft, maxAttempts) = lockoutManager.lockoutState else {
                Issue.record("expected unlocked lockout state, got \(lockoutManager.lockoutState)")
                return
            }
            #expect(attemptsLeft == maxAttempts)
        }
    }

    // MARK: recovery

    @Test func recoveryWaitsForKeychainToBecomeAvailable() throws {
        try Self.withPreservedDefaults {
            let env = try Env()
            let mnemonic = Self.mnemonicAccount()
            try env.accountStorage.save(account: mnemonic)
            try env.backend.set("1234", key: Self.pinKey)
            env.backend.readError = KeychainAccess.Status.interactionNotAllowed

            let managers = try env.managers()
            #expect(managers.recovery.isRecoveryNeeded)
            #expect(managers.lock.isSecureStateUnreadable)

            env.backend.readError = nil
            env.backend.unavailableReads[Self.pinKey] = 2 // still locked for the next two PIN reads
            let pinReads = env.backend.readCount(Self.pinKey)

            managers.recovery.recoverIfNeeded(waitUpTo: SecureStorageRecoveryManager.foregroundWait) // returns as soon as a read succeeds

            #expect(!managers.recovery.isRecoveryNeeded)
            #expect(env.backend.readCount(Self.pinKey) - pinReads > 1) // it kept trying within the one call
            #expect(!managers.lock.isSecureStateUnreadable)
            #expect(managers.lock.isLocked)
            #expect(managers.passcode.isPasscodeSet)
            #expect(managers.account.accounts.map(\.id) == [mnemonic.id])
        }
    }

    @Test func waitBudgetIsSpentOncePerForeground() throws {
        try Self.withPreservedDefaults {
            let env = try Env()
            try env.backend.set("1234", key: Self.pinKey)
            env.backend.keyReadErrors[Self.pinKey] = KeychainAccess.Status.interactionNotAllowed
            for key in Self.lockoutKeys {
                env.backend.keyReadErrors[key] = KeychainAccess.Status.authFailed // pending, but not waited for
            }

            let managers = try env.managers()
            let wait = SecureStorageRecoveryManager.foregroundWait

            // the PIN comes back after a few reads: the call sleeps and retries, and returns once only the
            // failed counters are left, which are not waited for
            env.backend.keyReadErrors[Self.pinKey] = nil
            env.backend.unavailableReads[Self.pinKey] = 2
            let pinReads = env.backend.readCount(Self.pinKey)
            managers.recovery.recoverIfNeeded(waitUpTo: wait)
            #expect(env.backend.readCount(Self.pinKey) - pinReads > 1)
            #expect(managers.passcode.isPasscodeSet)
            #expect(managers.recovery.isRecoveryNeeded)

            // the counters are now worth waiting for, but the budget is spent: a single attempt
            for key in Self.lockoutKeys {
                env.backend.keyReadErrors[key] = KeychainAccess.Status.interactionNotAllowed
            }
            var attemptsReads = env.backend.readCount(Self.attemptsKey)
            managers.recovery.recoverIfNeeded(waitUpTo: wait)
            #expect(env.backend.readCount(Self.attemptsKey) - attemptsReads == 1)
            #expect(managers.lock.isSecureStateUnreadable)

            managers.recovery.resetWaitBudget()

            // a new foreground period waits again
            env.backend.keyReadErrors = [:]
            env.backend.unavailableReads[Self.attemptsKey] = 2
            attemptsReads = env.backend.readCount(Self.attemptsKey)
            managers.recovery.recoverIfNeeded(waitUpTo: wait)
            #expect(env.backend.readCount(Self.attemptsKey) - attemptsReads > 1)
            #expect(!managers.recovery.isRecoveryNeeded)
            #expect(!managers.lock.isSecureStateUnreadable)
        }
    }

    @Test func recoveryPublishesAccountsOnce() throws {
        try Self.withPreservedDefaults {
            let env = try Env()
            let mnemonic = Self.mnemonicAccount()
            let ton = Self.account(id: "ton-watch", type: .tonAddress(address: "UQBX6Lp8tSWeWAsdmYLy6jcB3H3y6BVXrRwKSwBdwiaxeA8x"))
            try env.accountStorage.save(account: mnemonic)
            try env.accountStorage.save(account: ton)
            try env.backend.set("1234", key: Self.pinKey)
            env.backend.readError = KeychainAccess.Status.interactionNotAllowed

            let managers = try env.managers()

            // the PIN is unreadable: no account is visible or active, not even the watch account that did load
            #expect(managers.account.allAccounts.map(\.id) == [ton.id])
            #expect(managers.account.accounts.isEmpty)
            #expect(managers.account.activeAccount == nil)

            var accountsEmissions = [[Account]]()
            var activeEmissions = [Account?]()
            var cancellables = Set<AnyCancellable>()
            managers.account.accountsPublisher.sink { accountsEmissions.append($0) }.store(in: &cancellables)
            managers.account.activeAccountPublisher.sink { activeEmissions.append($0) }.store(in: &cancellables)

            env.backend.readError = nil
            managers.recovery.recoverIfNeeded(waitUpTo: 0)

            #expect(!managers.recovery.isRecoveryNeeded)
            #expect(accountsEmissions.map { Set($0.map(\.id)) } == [[mnemonic.id, ton.id]])
            #expect(activeEmissions.count == 1)
            #expect(activeEmissions.first??.id != nil)
        }
    }

    @Test func accountsStayAtLevelZeroWithoutPin() throws {
        try Self.withPreservedDefaults {
            let env = try Env()
            let ton = Self.account(id: "ton-watch", type: .tonAddress(address: "UQBX6Lp8tSWeWAsdmYLy6jcB3H3y6BVXrRwKSwBdwiaxeA8x"))
            try env.accountStorage.save(account: ton)

            let passcodeManager = env.passcodeManager()
            let accountManager = try env.accountManager(passcodeManager: passcodeManager)

            #expect(!passcodeManager.isPasscodeSet)
            #expect(passcodeManager.currentPasscodeLevel == 0)
            #expect(accountManager.accounts.map(\.id) == [ton.id])
            #expect(accountManager.activeAccount?.id == ton.id)
        }
    }

    @Test func recoveryDoesNotWaitForFailedItem() throws {
        try Self.withPreservedDefaults {
            let env = try Env()
            try env.backend.set("1234", key: Self.pinKey)
            env.backend.keyReadErrors[Self.pinKey] = KeychainAccess.Status.authFailed

            let managers = try env.managers()

            let pinReads = env.backend.readCount(Self.pinKey)
            managers.recovery.recoverIfNeeded(waitUpTo: 2)

            #expect(env.backend.readCount(Self.pinKey) - pinReads == 1) // a single attempt: a failed item is not waited for
            #expect(managers.recovery.isRecoveryNeeded)
            #expect(managers.lock.isSecureStateUnreadable)
            #expect(managers.lock.isLocked)
        }
    }
}

extension SecureStorageUnavailableTests {
    static let didLaunchOnceKey = "did_launch_once_key"

    struct Managers {
        let passcode: PasscodeManager
        let lockout: LockoutManager
        let lock: LockManager
        let account: AccountManager
        let recovery: SecureStorageRecoveryManager
    }

    struct Env {
        let backend = FakeKeychainBackend()
        let keychain: KeychainStorage
        let recordStorage: AccountRecordStorage
        let accountStorage: AccountStorage
        let activeAccountStorage: ActiveAccountStorage

        init() throws {
            let dbPool = try SecureStorageUnavailableTests.dbPool()
            keychain = KeychainStorage(backend: backend, logger: Logger(minLogLevel: .error))
            recordStorage = AccountRecordStorage(dbPool: dbPool)
            accountStorage = AccountStorage(keychainStorage: keychain, storage: recordStorage)
            activeAccountStorage = ActiveAccountStorage(dbPool: dbPool)
        }

        func passcodeManager() -> PasscodeManager {
            PasscodeManager(biometryManager: BiometryManager(userDefaultsStorage: UserDefaultsStorage()), keychainStorage: keychain)
        }

        func accountManager(passcodeManager: PasscodeManager) throws -> AccountManager {
            try AccountManager(passcodeManager: passcodeManager, accountStorage: accountStorage, activeAccountStorage: activeAccountStorage, initial: .success(accountStorage.loadAccounts()))
        }

        func keychainManager(hasAccountRecords: @escaping () -> Bool = { true }) -> KeychainManager {
            KeychainManager(storage: keychain, userDefaultsStorage: UserDefaultsStorage(), hasAccountRecords: hasAccountRecords)
        }

        func lockManager(passcodeManager: PasscodeManager, lockoutManager: LockoutManager, keychainManager: KeychainManager? = nil) -> LockManager {
            LockManager(
                passcodeManager: passcodeManager,
                lockoutManager: lockoutManager,
                keychainManager: keychainManager ?? self.keychainManager(),
                userDefaultsStorage: UserDefaultsStorage()
            )
        }

        func managers() throws -> Managers {
            let passcode = passcodeManager()
            let lockout = LockoutManager(keychainStorage: keychain)
            let keychainManager = keychainManager()
            let lock = lockManager(passcodeManager: passcode, lockoutManager: lockout, keychainManager: keychainManager)
            let account = try accountManager(passcodeManager: passcode)
            let recovery = SecureStorageRecoveryManager(
                keychainManager: keychainManager,
                passcodeManager: passcode,
                lockoutManager: lockout,
                accountManager: account,
                lockManager: lock,
                logger: Logger(minLogLevel: .error)
            )

            return Managers(passcode: passcode, lockout: lockout, lock: lock, account: account, recovery: recovery)
        }
    }

    /// Standard UserDefaults keys the managers under test may write: the launch flag and the biometry setting
    private static let preservedDefaultsKeys = [didLaunchOnceKey, "biometric_on_key", "biometric_enabled_type_key"]

    /// Runs `body` and puts the keys the managers may write back as they were: the tests run inside the app host
    static func withPreservedDefaults(_ body: () throws -> Void) throws {
        let saved = preservedDefaultsKeys.map { ($0, UserDefaults.standard.object(forKey: $0)) }
        defer {
            for (key, value) in saved {
                if let value {
                    UserDefaults.standard.set(value, forKey: key)
                } else {
                    UserDefaults.standard.removeObject(forKey: key)
                }
            }
        }

        try body()
    }

    private static func mnemonicAccount() -> Account {
        let words = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about".components(separatedBy: " ")
        return account(id: "mnemonic-\(UUID().uuidString)", type: .mnemonic(words: words, salt: "", bip39Compliant: true))
    }

    private static func account(id: String, type: AccountType) -> Account {
        Account(id: id, level: 0, name: id, type: type, origin: .restored, backedUp: true, fileBackedUp: false)
    }

    private static func lostRecord(id: String) -> AccountRecord {
        AccountRecord(id: id, level: 0, name: id, type: "mnemonic", origin: "restored", backedUp: true, fileBackedUp: false,
                      wordsKey: "mnemonic_\(id)_words", saltKey: nil, dataKey: nil, bip39Compliant: true)
    }

    /// The tables as StorageMigrator leaves them; the migrator itself touches the app keychain, so it is not run here
    private nonisolated static func dbPool() throws -> DatabasePool {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("secure-storage-unavailable-tests-\(UUID().uuidString).sqlite").path
        let dbPool = try DatabasePool(path: path)

        try dbPool.write { db in
            try db.create(table: AccountRecord.databaseTableName) { t in
                t.column(AccountRecord.Columns.id.name, .text).notNull().primaryKey()
                t.column(AccountRecord.Columns.level.name, .integer).notNull()
                t.column(AccountRecord.Columns.name.name, .text).notNull()
                t.column(AccountRecord.Columns.type.name, .text).notNull()
                t.column(AccountRecord.Columns.origin.name, .text).notNull()
                t.column(AccountRecord.Columns.backedUp.name, .boolean).notNull()
                t.column(AccountRecord.Columns.fileBackedUp.name, .boolean).notNull()
                t.column(AccountRecord.Columns.wordsKey.name, .text)
                t.column(AccountRecord.Columns.saltKey.name, .text)
                t.column(AccountRecord.Columns.dataKey.name, .text)
                t.column(AccountRecord.Columns.bip39Compliant.name, .boolean)
            }

            try db.create(table: ActiveAccount.databaseTableName) { t in
                t.column(ActiveAccount.Columns.level.name, .integer).notNull().primaryKey(onConflict: .replace)
                t.column(ActiveAccount.Columns.accountId.name, .text).notNull()
            }
        }

        return dbPool
    }
}
