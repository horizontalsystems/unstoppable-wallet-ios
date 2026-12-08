import MarketKit

/// The plugins `Core` was started with, indexed once at init. Immutable, safe to read from any thread.
public final class BlockchainRegistry {
    public let plugins: [BlockchainPlugin]
    /// Every described blockchain: registry order, then each plugin's descriptor order.
    public let supportedTypes: [BlockchainType]

    public let adapterCapabilities: [AdapterCapability]
    public let lifecycleCapabilities: [LifecycleCapability]
    public let networkSettingsCapabilities: [NetworkSettingsCapability]
    public let swapCapabilities: [SwapCapability]
    public let tokenCapabilities: [TokenCapability]
    public let accountCapabilities: [AccountCapability]
    public let addressCapabilities: [AddressCapability]
    public let walletConnectCapabilities: [WalletConnectCapability]
    public let paymentCapabilities: [PaymentCapability]
    public let settingsBackupCapabilities: [SettingsBackupCapability]
    public let sendCapabilities: [SendCapability]

    private let descriptorsByType: [BlockchainType: BlockchainDescriptor]
    private let pluginsByType: [BlockchainType: BlockchainPlugin]

    public init(plugins: [BlockchainPlugin]) {
        let (accepted, conflicts) = Self.resolve(plugins: plugins)

        if !conflicts.isEmpty {
            assertionFailure("Conflicting blockchain plugins dropped: \(conflicts)")
        }

        var descriptorsByType = [BlockchainType: BlockchainDescriptor]()
        var pluginsByType = [BlockchainType: BlockchainPlugin]()

        for plugin in accepted {
            for descriptor in plugin.descriptors {
                descriptorsByType[descriptor.type] = descriptor
                pluginsByType[descriptor.type] = plugin
            }
        }

        self.plugins = accepted
        supportedTypes = accepted.flatMap { $0.descriptors.map(\.type) }
        self.descriptorsByType = descriptorsByType
        self.pluginsByType = pluginsByType
        adapterCapabilities = accepted.compactMap { $0 as? AdapterCapability }
        lifecycleCapabilities = accepted.compactMap { $0 as? LifecycleCapability }
        networkSettingsCapabilities = accepted.compactMap { $0 as? NetworkSettingsCapability }
        swapCapabilities = accepted.compactMap { $0 as? SwapCapability }
        tokenCapabilities = accepted.compactMap { $0 as? TokenCapability }
        accountCapabilities = accepted.compactMap { $0 as? AccountCapability }
        addressCapabilities = accepted.compactMap { $0 as? AddressCapability }
        walletConnectCapabilities = accepted.compactMap { $0 as? WalletConnectCapability }
        paymentCapabilities = accepted.compactMap { $0 as? PaymentCapability }
        sendCapabilities = accepted.compactMap { $0 as? SendCapability }

        let (settingsBackupAccepted, settingsBackupConflicts) = Self.resolve(settingsBackupCapabilities: accepted.compactMap { $0 as? SettingsBackupCapability })

        if !settingsBackupConflicts.isEmpty {
            assertionFailure("Conflicting settings backup keys dropped: \(settingsBackupConflicts)")
        }

        settingsBackupCapabilities = settingsBackupAccepted
    }

    public func descriptor(for type: BlockchainType) -> BlockchainDescriptor? {
        descriptorsByType[type]
    }

    public func plugin(for type: BlockchainType) -> BlockchainPlugin? {
        pluginsByType[type]
    }

    public func plugin<T: BlockchainPlugin>(_: T.Type) -> T? {
        for plugin in plugins {
            if let plugin = plugin as? T {
                return plugin
            }
        }

        return nil
    }

    public func adapterCapability(for type: BlockchainType) -> AdapterCapability? {
        pluginsByType[type] as? AdapterCapability
    }

    public func swapCapability(for type: BlockchainType) -> SwapCapability? {
        pluginsByType[type] as? SwapCapability
    }

    public func addressCapability(for type: BlockchainType) -> AddressCapability? {
        pluginsByType[type] as? AddressCapability
    }

    public func accountCapability(for type: BlockchainType) -> AccountCapability? {
        pluginsByType[type] as? AccountCapability
    }

    public func restoreSettingsCapability(for type: BlockchainType) -> RestoreSettingsCapability? {
        pluginsByType[type] as? RestoreSettingsCapability
    }

    public func networkSettingsCapability(for type: BlockchainType) -> NetworkSettingsCapability? {
        pluginsByType[type] as? NetworkSettingsCapability
    }

    public func receiveCapability(for type: BlockchainType) -> ReceiveCapability? {
        pluginsByType[type] as? ReceiveCapability
    }

    public func tokenPageCapability(for type: BlockchainType) -> TokenPageCapability? {
        pluginsByType[type] as? TokenPageCapability
    }

    public func transactionSummary(record: TransactionRecord) -> TransactionSummary? {
        (pluginsByType[record.source.blockchainType] as? TransactionPresentationCapability)?.summary(record: record)
    }

    /// The actions the plugin of the record's blockchain offers on it, in its order.
    func transactionActions(record: TransactionRecord, adapter: ITransactionsAdapter?) -> [TransactionAction] {
        (pluginsByType[record.source.blockchainType] as? TransactionPresentationCapability)?.transactionActions(record: record, adapter: adapter) ?? []
    }

    /// The watch account the first plugin, in registry order, opens with `viewingKey`.
    func watchAccountType(viewingKey: String) -> AccountType? {
        for capability in accountCapabilities {
            if let accountType = capability.watchAccountType(viewingKey: viewingKey) {
                return accountType
            }
        }

        return nil
    }

    /// The watch address the first plugin, in registry order, derives for the account.
    func watchAddress(accountType: AccountType) -> String? {
        for capability in accountCapabilities {
            if let address = capability.watchAddress(accountType: accountType) {
                return address
            }
        }

        return nil
    }

    func bootstrap(context: PluginContext) throws {
        try bootstrap { try $0.bootstrap(context: context) }
    }

    func bootstrap(using run: (BlockchainPlugin) throws -> Void) throws {
        for plugin in plugins {
            try run(plugin)
        }
    }
}

extension BlockchainRegistry {
    struct Conflict: Equatable {
        let pluginId: String
        let blockchainType: BlockchainType?
    }

    /// Walks `plugins` in order and drops, whole, a plugin whose id or one of whose blockchain types
    /// is already claimed by an accepted plugin: the first one wins.
    static func resolve(plugins: [BlockchainPlugin]) -> (accepted: [BlockchainPlugin], conflicts: [Conflict]) {
        var accepted = [BlockchainPlugin]()
        var conflicts = [Conflict]()
        var claimedIds = Set<String>()
        var claimedTypes = Set<BlockchainType>()

        for plugin in plugins {
            if claimedIds.contains(plugin.id) {
                conflicts.append(Conflict(pluginId: plugin.id, blockchainType: nil))
                continue
            }

            if let claimed = plugin.descriptors.first(where: { claimedTypes.contains($0.type) }) {
                conflicts.append(Conflict(pluginId: plugin.id, blockchainType: claimed.type))
                continue
            }

            claimedIds.insert(plugin.id)
            claimedTypes.formUnion(plugin.descriptors.map(\.type))
            accepted.append(plugin)
        }

        return (accepted, conflicts)
    }

    /// Walks `capabilities` in order and drops one whose settings backup key a core section of `SettingsBackup` owns,
    /// or an accepted capability already claimed: the first one wins. The conflicts are the dropped keys.
    static func resolve(settingsBackupCapabilities capabilities: [SettingsBackupCapability]) -> (accepted: [SettingsBackupCapability], conflicts: [String]) {
        var accepted = [SettingsBackupCapability]()
        var conflicts = [String]()
        var claimedKeys = Set<String>()

        for capability in capabilities {
            let key = capability.settingsBackupKey

            if SettingsBackup.CodingKeys(stringValue: key) != nil || !claimedKeys.insert(key).inserted {
                conflicts.append(key)
                continue
            }

            accepted.append(capability)
        }

        return (accepted, conflicts)
    }
}
