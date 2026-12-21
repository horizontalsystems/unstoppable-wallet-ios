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

    private var drainingAdapters = false

    private func refresh(onRecovery: (() -> Void)? = nil) {
        let observed = resolveState()
        let pending = AccountStorage.withWrite {
            if observed == .passcodeNotSet, !Self.invalidationPending {
                UserDefaultsStorage().set(value: true, for: Self.pendingKey)
            }
            return Self.invalidationPending
        }

        guard pending else {
            state = observed
            return
        }
        guard !drainingAdapters else { return }
        drainingAdapters = true
        state = .unknown
        accountManager.syncDevicePasscodeState()
        walletManager.invalidateWallets(accountId: nil) { [weak self] in
            self?.finishInvalidation(onRecovery: onRecovery)
        }
    }

    private func finishInvalidation(onRecovery: (() -> Void)?) {
        defer { drainingAdapters = false }
        do {
            try accountManager.clear()
            try walletManager.clearWallets()
        } catch {
            // Keep the persisted gate closed and retry on the next foreground.
            return
        }
        AccountStorage.withWrite {
            UserDefaultsStorage().set(value: false, for: Self.pendingKey)
        }
        accountManager.syncDevicePasscodeState()
        state = resolveState()
        onRecovery?()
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
    func handleForeground(onRecovery: @escaping () -> Void) {
        refresh(onRecovery: onRecovery)
    }
}
