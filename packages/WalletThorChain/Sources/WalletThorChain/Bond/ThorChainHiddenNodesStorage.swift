import Foundation
import WalletCore

/// The nodes each account hid. The user defaults cannot be listed by prefix, so the accounts that have a set are kept
/// under a key of their own, for the cleanup of removed accounts.
final class ThorChainHiddenNodesStorage {
    private static let accountsKey = "thorchain_hidden_nodes_accounts"

    private let userDefaultsStorage: UserDefaultsStorage
    private let lock = NSLock()

    init(userDefaultsStorage: UserDefaultsStorage) {
        self.userDefaultsStorage = userDefaultsStorage
    }

    func nodes(accountId: String) -> Set<String> {
        lock.withLock {
            Set(userDefaultsStorage.value(for: Self.key(accountId: accountId)) ?? [String]())
        }
    }

    func set(nodes: Set<String>, accountId: String) {
        lock.withLock {
            var accountIds = accountIds
            write(nodes: nodes, accountId: accountId)

            if nodes.isEmpty {
                accountIds.remove(accountId)
            } else {
                accountIds.insert(accountId)
            }

            write(accountIds: accountIds)
        }
    }

    func clear(exceptAccountIds: [String]) {
        lock.withLock {
            let accountIds = accountIds
            let kept = accountIds.intersection(exceptAccountIds)

            guard kept != accountIds else {
                return
            }

            for accountId in accountIds.subtracting(kept) {
                write(nodes: [], accountId: accountId)
            }

            write(accountIds: kept)
        }
    }

    private var accountIds: Set<String> {
        Set(userDefaultsStorage.value(for: Self.accountsKey) ?? [String]())
    }

    private func write(nodes: Set<String>, accountId: String) {
        userDefaultsStorage.set(value: nodes.isEmpty ? nil : nodes.sorted(), for: Self.key(accountId: accountId))
    }

    private func write(accountIds: Set<String>) {
        userDefaultsStorage.set(value: accountIds.isEmpty ? nil : accountIds.sorted(), for: Self.accountsKey)
    }

    private static func key(accountId: String) -> String {
        "thorchain_hidden_nodes_\(accountId)"
    }
}
