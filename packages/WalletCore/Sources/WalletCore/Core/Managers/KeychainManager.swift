import HsExtensions

class KeychainManager {
    private let keyDidLaunchOnce = "did_launch_once_key"

    private let storage: KeychainStorage
    private let userDefaultsStorage: UserDefaultsStorage
    private let hasAccountRecords: () throws -> Bool

    /// The first-launch wipe failed because the keychain is unavailable (device locked). While pending the app stays
    /// closed (see `LockManager`), so nothing can be written that the deferred wipe would then delete
    @DistinctPublished private(set) var isClearPending = false

    /// Called after a successful first-launch wipe, so state read from the keychain before it is read again
    var onCleared: (() -> Void)?

    init(storage: KeychainStorage, userDefaultsStorage: UserDefaultsStorage, hasAccountRecords: @escaping () throws -> Bool) {
        self.storage = storage
        self.userDefaultsStorage = userDefaultsStorage
        self.hasAccountRecords = hasAccountRecords
    }

    private func markLaunched() {
        userDefaultsStorage.set(value: true, for: keyDidLaunchOnce)
    }

    /// Returns whether the wipe ran (and `onCleared` was called)
    @discardableResult
    private func clearOnFirstLaunch() -> Bool {
        do {
            try storage.clear()
            markLaunched()
            isClearPending = false
            onCleared?()
            return true
        } catch {
            if KeychainStorage.classify(error: error).isUnavailable {
                // device locked: the wipe is deferred to the recovery step, which retries it once readable
                isClearPending = true
            } else {
                // any other failure is not retried: the launch counts as done, as before this change
                markLaunched()
                isClearPending = false
            }

            return false
        }
    }
}

extension KeychainManager {
    func handleLaunch() {
        let didLaunchOnce = userDefaultsStorage.value(for: keyDidLaunchOnce) ?? false

        guard !didLaunchOnce else {
            return
        }

        // account records in the database mean this is not a fresh install: never wipe their secrets
        guard let hasRecords = try? hasAccountRecords() else {
            isClearPending = true
            return
        }
        if hasRecords {
            markLaunched()
            return
        }

        clearOnFirstLaunch()
    }

    /// Re-runs a deferred first-launch wipe. Returns whether the wipe ran in this call (and `onCleared` was called)
    @discardableResult
    func retryIfNeeded() -> Bool {
        guard isClearPending else {
            return false
        }

        // records written since launch: the wipe can no longer be told apart from deleting the user's secrets
        guard let hasRecords = try? hasAccountRecords() else {
            isClearPending = true
            return false
        }
        if hasRecords {
            markLaunched()
            isClearPending = false
            return false
        }

        return clearOnFirstLaunch()
    }
}
