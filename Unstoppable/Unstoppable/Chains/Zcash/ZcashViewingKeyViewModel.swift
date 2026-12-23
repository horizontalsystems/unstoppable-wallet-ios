import Combine
import WalletCore
import WalletZcash

@MainActor
final class ZcashViewingKeyViewModel: ObservableObject {
    @Published private(set) var key = ""

    private var task: Task<Void, Never>?

    init(accountType: AccountType) {
        // deriving from a seed runs the Rust key derivation, which is kept off the main thread
        task = Task { [weak self] in
            let key = await Task.detached(priority: .userInitiated) {
                ZcashKeys.unifiedFullViewingKey(accountType: accountType)
            }.value

            self?.apply(key: key)
        }
    }

    deinit {
        task?.cancel()
    }

    private func apply(key: String?) {
        guard !Task.isCancelled else {
            return
        }

        self.key = key ?? ""
    }

    func copy() {
        CopyHelper.copyAndNotify(value: key)
        stat(page: .zcashViewingKey, event: .copyZcashViewingKey)
    }
}
