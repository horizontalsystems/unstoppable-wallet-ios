import WalletCore

/// The Monero account each app account shows, kept in the user defaults.
class MoneroActiveAccountStorage {
    private let userDefaultsStorage: UserDefaultsStorage

    init(userDefaultsStorage: UserDefaultsStorage) {
        self.userDefaultsStorage = userDefaultsStorage
    }

    /// Keyed per app account, matching Android's convention
    func activeAccount(accountId: String) -> Int {
        userDefaultsStorage.value(for: "monero_active_account_\(accountId)") ?? 0
    }

    func setActiveAccount(accountId: String, index: Int) {
        userDefaultsStorage.set(value: index, for: "monero_active_account_\(accountId)")
    }
}
