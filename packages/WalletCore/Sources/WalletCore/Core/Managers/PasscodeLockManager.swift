import HsExtensions
import LocalAuthentication

public class PasscodeLockManager {
    private let accountManager: AccountManager
    private let walletManager: WalletManager

    @DistinctPublished private(set) var state: PasscodeLockState = .passcodeSet {
        didSet {
            switch state {
            case .passcodeNotSet: onSecureStorageInvalidation()
            default: ()
            }
        }
    }

    public init(accountManager: AccountManager, walletManager: WalletManager) {
        self.accountManager = accountManager
        self.walletManager = walletManager

        state = resolveState()
    }

    private func onSecureStorageInvalidation() {
        guard (try? accountManager.clear()) != nil else { return }
        walletManager.clearWallets()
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
        state = resolveState()
    }
}
