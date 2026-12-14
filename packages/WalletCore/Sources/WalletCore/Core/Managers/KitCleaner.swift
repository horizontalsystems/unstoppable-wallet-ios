import Foundation

public class KitCleaner {
    private let accountManager: AccountManager
    private let registry: BlockchainRegistry

    public init(accountManager: AccountManager, registry: BlockchainRegistry) {
        self.accountManager = accountManager
        self.registry = registry
    }
}

public extension KitCleaner {
    func clear() {
        // every account with a DB record, including those whose secrets cannot be read yet (device locked)
        let accountIds = accountManager.allRecordIds
        let lifecycleCapabilities = registry.lifecycleCapabilities

        DispatchQueue.global(qos: .background).async {
            try? BitcoinAdapter.clear(except: accountIds)
            try? LitecoinAdapter.clear(except: accountIds)
            try? BitcoinCashAdapter.clear(except: accountIds)
            try? DashAdapter.clear(except: accountIds)
            try? EvmAdapter.clear(except: accountIds)
            try? TronAdapter.clear(except: accountIds)
            for capability in lifecycleCapabilities {
                try? capability.clear(exceptAccountIds: accountIds)
            }
        }
    }
}
