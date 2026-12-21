import HsExtensions
import LocalAuthentication

public class PasscodeLockManager {
    private let accountManager: AccountManager
    private let walletManager: WalletManager

    private static let pendingKey = "pending_device_passcode_invalidation"

    /// Accessed under the account write lock. A new device PIN cannot cancel a
    /// pending wipe. Keep account and wallet creation closed until both stores clear.
    static var invalidationPending: Bool {
        UserDefaults.standard.bool(forKey: pendingKey)
    }

    @DistinctPublished private(set) var state: PasscodeLockState = .unknown

    public init(accountManager: AccountManager, walletManager: WalletManager) {
        self.accountManager = accountManager
        self.walletManager = walletManager

        refresh()
    }

    private func refresh() {
        let observed = resolveState()
        let pending = AccountStorage.withWrite {
            if observed == .passcodeNotSet, !Self.invalidationPending {
                UserDefaultsStorage().set(value: true, for: Self.pendingKey)
            }
            return Self.invalidationPending
        }

        if pending {
            walletManager.suspendWallets()
            accountManager.syncDevicePasscodeState()
            // No account writes are admitted during cleanup, including from
            // synchronous account publisher callbacks.
            do {
                try accountManager.clear()
                try walletManager.clearWallets()
            } catch {
                state = .unknown
                return
            }
            AccountStorage.withWrite {
                UserDefaultsStorage().set(value: false, for: Self.pendingKey)
            }
            accountManager.syncDevicePasscodeState()
        }
        state = observed
    }

    private func resolveState() -> PasscodeLockState {
        var error: NSError?

        if LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            return .passcodeSet
        }

        if let error = error as? LAError {
            switch error.code {
            case LAError.passcodeNotSet: return .passcodeNotSet
            default: ()
            }
        }

        return .unknown
    }
}

extension PasscodeLockManager {
    func handleForeground() {
        refresh()
    }
}
