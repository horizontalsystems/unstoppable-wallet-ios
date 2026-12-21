import Foundation
import HsToolKit

/// Re-reads keychain state that could not be read earlier (typically: the process started while the device was locked).
/// Runs on the main thread, before a scene is shown and on return to the foreground, never from `Core.init`.
class SecureStorageRecoveryManager {
    /// How long a scene about to be shown, or the app returning to the foreground, waits for the keychain
    static let foregroundWait: TimeInterval = 2

    private let pollInterval: TimeInterval = 0.1

    private let keychainManager: KeychainManager
    private let passcodeManager: PasscodeManager
    private let lockoutManager: LockoutManager
    private let accountManager: AccountManager
    private let lockManager: LockManager
    private let logger: Logger

    /// A wait has slept in this foreground period: later calls make a single attempt until the app has been
    /// in the background again, so one launch never blocks the main thread for two waits in a row
    private var isWaitBudgetSpent = false
    private var didLogStillPending = false

    init(keychainManager: KeychainManager, passcodeManager: PasscodeManager, lockoutManager: LockoutManager,
         accountManager: AccountManager, lockManager: LockManager, logger: Logger)
    {
        self.keychainManager = keychainManager
        self.passcodeManager = passcodeManager
        self.lockoutManager = lockoutManager
        self.accountManager = accountManager
        self.lockManager = lockManager
        self.logger = logger
    }

    /// Something pending is still worth waiting for: a failure that is `.unavailable` (device locked).
    /// A `.failed` item is not waited for; it is only retried on the next call. The lockout counters count only while
    /// a PIN is set (without one they are not needed). A pending clear is always "device locked" (see `KeychainManager`)
    private var isWaitable: Bool {
        keychainManager.isClearPending
            || (passcodeManager.isPasscodeUnreadable && passcodeManager.isPasscodeUnavailable)
            || (passcodeManager.isPasscodeSet && lockoutManager.isLockoutUnreadable && lockoutManager.isLockoutUnavailable)
            || accountManager.hasUnavailableAccounts
    }

    private var pendingDescription: String {
        var items = [String]()

        if keychainManager.isClearPending {
            items.append("keychainClear")
        }
        if passcodeManager.isPasscodeUnreadable {
            items.append(passcodeManager.isPasscodeUnavailable ? "passcode(unavailable)" : "passcode(failed)")
        }
        if lockoutManager.isLockoutUnreadable {
            items.append(lockoutManager.isLockoutUnavailable ? "lockout(unavailable)" : "lockout(failed)")
        }
        if accountManager.hasUnavailableAccounts {
            items.append("accounts")
        }
        if accountManager.hasPendingMaintenance {
            items.append("accountMaintenance")
        }

        return items.joined(separator: ", ")
    }

    private func attempt() {
        var wasUnreadable = lockManager.isSecureStateUnreadable

        if keychainManager.retryIfNeeded() {
            // the wipe ran: `onCleared` has re-read the PIN and counters and opened or locked the app if they are
            // readable, so only a change after this point still needs `handleSecureStorageRestored()`
            wasUnreadable = lockManager.isSecureStateUnreadable
        }

        // while the first-launch wipe is pending, a read could adopt the previous install's PIN or secrets
        if !keychainManager.isClearPending {
            // one emission of accounts / active account for the whole attempt, after the passcode level and the
            // recovered accounts are both in place
            accountManager.batchUpdates {
                passcodeManager.reloadIfNeeded()
                lockoutManager.reloadIfNeeded()
                accountManager.reloadIfNeeded()
            }
        }

        lockManager.syncSecureState()

        if wasUnreadable, !lockManager.isSecureStateUnreadable {
            lockManager.handleSecureStorageRestored()
        }
    }

    private func log(_ message: String) {
        logger.log(level: .error, message: message, context: ["Keychain"], save: true)
    }
}

extension SecureStorageRecoveryManager {
    var isRecoveryNeeded: Bool {
        keychainManager.isClearPending
            || passcodeManager.isPasscodeUnreadable
            || lockoutManager.isLockoutUnreadable
            || accountManager.hasUnavailableAccounts
            || accountManager.hasPendingMaintenance
    }

    /// Repeats a recovery attempt every 100 ms until nothing is pending, nothing pending is worth waiting for,
    /// or `maxWait` has passed. `maxWait == 0` makes a single attempt, and so does every call after a wait has slept
    /// in the same foreground period (see `resetWaitBudget()`). Blocks the calling (main) thread
    func recoverIfNeeded(waitUpTo maxWait: TimeInterval) {
        guard isRecoveryNeeded else {
            return
        }

        let maxWait = isWaitBudgetSpent ? 0 : maxWait
        let start = ProcessClock.uptime
        var didSleep = false

        defer {
            if maxWait > 0, didSleep {
                isWaitBudgetSpent = true
            }
        }

        while true {
            attempt()

            let elapsed = ProcessClock.uptime - start

            if !isRecoveryNeeded {
                log("Secure storage recovered after \(String(format: "%.2f", elapsed))s, \(String(format: "%.1f", ProcessClock.secondsSinceStart))s since process start")
                return
            }

            guard isWaitable, elapsed + pollInterval <= maxWait else {
                if maxWait > 0 {
                    logStillPending(elapsed: elapsed)
                }

                return
            }

            Thread.sleep(forTimeInterval: pollInterval)
            didSleep = true
        }
    }

    /// Called when the app enters the background: the next foreground period may wait again
    func resetWaitBudget() {
        isWaitBudgetSpent = false
    }

    private func logStillPending(elapsed: TimeInterval) {
        guard !didLogStillPending else {
            return
        }

        didLogStillPending = true
        log("Secure storage still pending after \(String(format: "%.2f", elapsed))s: \(pendingDescription)")
    }
}
