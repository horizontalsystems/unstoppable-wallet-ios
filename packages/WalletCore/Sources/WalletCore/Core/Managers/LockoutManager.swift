import Foundation
import HsExtensions

class LockoutManager {
    private static let unlockAttemptsKey = "unlock_attempts_keychain_key"
    private static let unlockUptimeKey = "unlock_uptime_keychain_key"
    private static let lastKnownUptimeKey = "last_known_uptime_keychain_key"

    private let maxAttempts = 5

    private var keychainStorage: KeychainStorage
    private var timer: Timer?

    @PostPublished private(set) var lockoutState: LockoutState = .unlocked(attemptsLeft: 0, maxAttempts: 0)

    /// The stored counters could not be read: the in-memory defaults must never replace them
    @DistinctPublished private(set) var isLockoutUnreadable = false
    /// The last failed read was `KeychainReadError.unavailable` (device locked), worth waiting for
    private(set) var isLockoutUnavailable = false

    /// Set while values just read from the keychain are applied, so the `didSet` blocks do not write them back
    private var isApplyingStoredValues = false

    private var canWrite: Bool {
        !isLockoutUnreadable && !isApplyingStoredValues
    }

    private var unlockAttempts: Int {
        didSet {
            guard canWrite else {
                return
            }

            try? keychainStorage.set(value: unlockAttempts, for: Self.unlockAttemptsKey)
        }
    }

    private var unlockUptime: TimeInterval {
        didSet {
            guard canWrite else {
                return
            }

            try? keychainStorage.set(value: unlockUptime, for: Self.unlockUptimeKey)
        }
    }

    private var lastKnownUptime: TimeInterval {
        didSet {
            guard canWrite else {
                return
            }

            try? keychainStorage.set(value: lastKnownUptime, for: Self.lastKnownUptimeKey)
        }
    }

    init(keychainStorage: KeychainStorage) {
        self.keychainStorage = keychainStorage

        let uptime = Self.uptime

        do {
            let values = try Self.read(keychainStorage: keychainStorage)

            unlockAttempts = values.attempts ?? 0
            unlockUptime = values.unlockUptime ?? uptime
            lastKnownUptime = values.lastKnownUptime ?? uptime
        } catch {
            unlockAttempts = 0
            unlockUptime = uptime
            lastKnownUptime = uptime

            isLockoutUnreadable = true
            isLockoutUnavailable = (error as? KeychainReadError)?.isUnavailable ?? false
        }

        syncState()
    }

    private static func read(keychainStorage: KeychainStorage) throws -> (attempts: Int?, unlockUptime: TimeInterval?, lastKnownUptime: TimeInterval?) {
        let attempts: Int? = try keychainStorage.read(for: unlockAttemptsKey)
        let unlockUptime: TimeInterval? = try keychainStorage.read(for: unlockUptimeKey)
        let lastKnownUptime: TimeInterval? = try keychainStorage.read(for: lastKnownUptimeKey)

        return (attempts, unlockUptime, lastKnownUptime)
    }

    private static var uptime: TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    private var lockoutInterval: TimeInterval {
        if unlockAttempts == maxAttempts {
            return 5 * 60
        } else if unlockAttempts == maxAttempts + 1 {
            return 10 * 60
        } else if unlockAttempts == maxAttempts + 2 {
            return 15 * 60
        } else {
            return 30 * 60
        }
    }

    /// Reads the three counters and applies them. On failure an unreadable state is entered (defaults in memory,
    /// no writes) when it was readable before, so a failed forced re-read does not keep stale values
    @discardableResult
    private func reload() -> Bool {
        do {
            let values = try Self.read(keychainStorage: keychainStorage)
            let uptime = Self.uptime

            do {
                isApplyingStoredValues = true
                defer { isApplyingStoredValues = false }

                unlockAttempts = values.attempts ?? 0
                unlockUptime = values.unlockUptime ?? uptime
                lastKnownUptime = values.lastKnownUptime ?? uptime
            }

            isLockoutUnavailable = false
            isLockoutUnreadable = false
            syncState()

            return true
        } catch {
            isLockoutUnavailable = (error as? KeychainReadError)?.isUnavailable ?? false

            if !isLockoutUnreadable {
                isLockoutUnreadable = true
                applyDefaults()
                syncState()
            }

            return false
        }
    }

    private func applyDefaults() {
        let uptime = Self.uptime

        unlockAttempts = 0
        unlockUptime = uptime
        lastKnownUptime = uptime
    }
}

extension LockoutManager {
    /// Re-reads the counters while they are unreadable. Returns whether they are now known
    @discardableResult
    func reloadIfNeeded() -> Bool {
        guard isLockoutUnreadable else {
            return true
        }

        return reload()
    }

    /// Re-reads the counters even though they were read: the first-launch keychain wipe ran after `init`
    func reloadAfterKeychainClear() {
        reload()
    }

    /// Called before a first PIN is saved. Unreadable counters have no PIN to protect then, so they are reset to
    /// their defaults and written. Throws when a write fails; the PIN is then not saved
    func resetIfUnreadable() throws {
        guard isLockoutUnreadable else {
            return
        }

        let uptime = Self.uptime

        try keychainStorage.set(value: 0, for: Self.unlockAttemptsKey)
        try keychainStorage.set(value: uptime, for: Self.unlockUptimeKey)
        try keychainStorage.set(value: uptime, for: Self.lastKnownUptimeKey)

        // still unreadable here, so the didSet blocks do not write the values again
        unlockAttempts = 0
        unlockUptime = uptime
        lastKnownUptime = uptime

        isLockoutUnavailable = false
        isLockoutUnreadable = false
        syncState()
    }

    func syncState() {
        timer?.invalidate()

        if unlockAttempts < maxAttempts {
            lockoutState = .unlocked(attemptsLeft: maxAttempts - unlockAttempts, maxAttempts: maxAttempts)
        } else {
            let uptime = Self.uptime

            // detect device reboot (when rebooted - uptime resets)
            if lastKnownUptime > uptime {
                let previousRemaining = unlockUptime - lastKnownUptime

                unlockUptime = uptime + previousRemaining
                lastKnownUptime = uptime
            }

            let timeRemaining = max(0, unlockUptime - uptime)

            if timeRemaining > 0 {
                lastKnownUptime = uptime

                lockoutState = .locked(unlockDate: Date().addingTimeInterval(timeRemaining))
                timer = Timer.scheduledTimer(withTimeInterval: timeRemaining, repeats: false) { [weak self] _ in
                    self?.syncState()
                }
            } else {
                lockoutState = .unlocked(attemptsLeft: 1, maxAttempts: maxAttempts)
            }
        }
    }

    /// Not reachable while unreadable: the PIN screen is not offered then (see LockManager)
    func didUnlock() {
        guard !isLockoutUnreadable else {
            return
        }

        unlockAttempts = 0
        syncState()
    }

    func didFailUnlock() {
        guard !isLockoutUnreadable else {
            return
        }

        unlockAttempts += 1

        let uptime = Self.uptime
        unlockUptime = uptime + lockoutInterval
        lastKnownUptime = uptime

        syncState()
    }
}

enum LockoutState {
    case unlocked(attemptsLeft: Int, maxAttempts: Int)
    case locked(unlockDate: Date)

    var isLocked: Bool {
        switch self {
        case .unlocked: return false
        case .locked: return true
        }
    }

    var isAttempted: Bool {
        switch self {
        case let .unlocked(attemptsLeft, maxAttempts): return attemptsLeft != maxAttempts
        case .locked: return true
        }
    }
}
