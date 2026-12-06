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
        let accountIds = accountManager.allAccounts.map(\.id)
        let lifecycleCapabilities = registry.lifecycleCapabilities

        DispatchQueue.global(qos: .background).async {
            try? BitcoinAdapter.clear(except: accountIds)
            try? LitecoinAdapter.clear(except: accountIds)
            try? BitcoinCashAdapter.clear(except: accountIds)
            #if canImport(DashKit)
                try? DashAdapter.clear(except: accountIds)
            #endif
            try? EvmAdapter.clear(except: accountIds)
            #if canImport(ZODLSwiftWalletSDK)
                try? ZcashAdapter.clear(except: accountIds)
            #endif
            try? TronAdapter.clear(except: accountIds)
            #if canImport(MoneroKit)
                try? MoneroAdapter.clear(except: accountIds)
            #endif
            for capability in lifecycleCapabilities {
                try? capability.clear(exceptAccountIds: accountIds)
            }
        }
    }
}
