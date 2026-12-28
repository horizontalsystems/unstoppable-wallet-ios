import MarketKit
import SwiftUI

/// The plugins `Core` was started with, indexed once at init. Immutable, so its lists are safe to read from any thread;
/// the `ChainUI` providers it holds are called on the main thread only.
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
    public let restoreModeBackupCapabilities: [RestoreModeBackupCapability]
    public let signingCapabilities: [SigningCapability]

    /// The host's UI providers of the accepted plugins, in registration order.
    public let chainUIs: [ChainUI]
    /// Asked in turn for a handler that does not name its blockchain: the first provider of each plugin, in
    /// registration order; a second provider of the same kind for a plugin is never asked.
    private let spendStepUIs: [SpendStepUI]
    private let preSendSettingsUIs: [PreSendSettingsUI]

    /// The providers of each kind by `pluginId`. One rule for every kind: the first registered for a plugin wins, and
    /// a second provider of the same kind for that plugin is never asked.
    private let receiveUIsByPluginId: [String: ReceiveUI]
    private let tokenPageUIsByPluginId: [String: TokenPageUI]
    private let networkSettingsUIsByPluginId: [String: NetworkSettingsUI]
    private let keyScreensUIsByPluginId: [String: KeyScreensUI]
    private let feeSettingsUIsByPluginId: [String: FeeSettingsUI]
    private let preSwapUIsByPluginId: [String: PreSwapUI]
    private let spendStepUIsByPluginId: [String: SpendStepUI]
    private let preSendSettingsUIsByPluginId: [String: PreSendSettingsUI]
    private let resendUIsByPluginId: [String: ResendUI]

    private let descriptorsByType: [BlockchainType: BlockchainDescriptor]
    private let pluginsByType: [BlockchainType: BlockchainPlugin]

    /// `chainUIs`: the host's UI providers; one whose `pluginId` names no accepted plugin is dropped.
    public init(plugins: [BlockchainPlugin], chainUIs: [ChainUI] = []) {
        let (accepted, conflicts) = Self.resolve(plugins: plugins)

        if !conflicts.isEmpty {
            assertionFailure("Conflicting blockchain plugins dropped: \(conflicts)")
        }

        let (acceptedUIs, orphanUIs) = Self.resolve(chainUIs: chainUIs, pluginIds: Set(accepted.map(\.id)))

        if !orphanUIs.isEmpty {
            assertionFailure("Chain UI providers without a plugin dropped: \(orphanUIs)")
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
        restoreModeBackupCapabilities = accepted.compactMap { $0 as? RestoreModeBackupCapability }
        signingCapabilities = accepted.compactMap { $0 as? SigningCapability }

        self.chainUIs = acceptedUIs
        spendStepUIs = Self.firstOfEachPlugin(acceptedUIs.compactMap { $0 as? SpendStepUI }) { $0.pluginId }
        preSendSettingsUIs = Self.firstOfEachPlugin(acceptedUIs.compactMap { $0 as? PreSendSettingsUI }) { $0.pluginId }

        receiveUIsByPluginId = Self.firstByPluginId(acceptedUIs.compactMap { $0 as? ReceiveUI }) { $0.pluginId }
        tokenPageUIsByPluginId = Self.firstByPluginId(acceptedUIs.compactMap { $0 as? TokenPageUI }) { $0.pluginId }
        networkSettingsUIsByPluginId = Self.firstByPluginId(acceptedUIs.compactMap { $0 as? NetworkSettingsUI }) { $0.pluginId }
        keyScreensUIsByPluginId = Self.firstByPluginId(acceptedUIs.compactMap { $0 as? KeyScreensUI }) { $0.pluginId }
        feeSettingsUIsByPluginId = Self.firstByPluginId(acceptedUIs.compactMap { $0 as? FeeSettingsUI }) { $0.pluginId }
        preSwapUIsByPluginId = Self.firstByPluginId(acceptedUIs.compactMap { $0 as? PreSwapUI }) { $0.pluginId }
        spendStepUIsByPluginId = Self.firstByPluginId(spendStepUIs) { $0.pluginId }
        preSendSettingsUIsByPluginId = Self.firstByPluginId(preSendSettingsUIs) { $0.pluginId }
        resendUIsByPluginId = Self.firstByPluginId(acceptedUIs.compactMap { $0 as? ResendUI }) { $0.pluginId }

        let (settingsBackupAccepted, settingsBackupConflicts) = Self.resolve(settingsBackupCapabilities: accepted.compactMap { $0 as? SettingsBackupCapability })

        if !settingsBackupConflicts.isEmpty {
            assertionFailure("Conflicting settings backup keys dropped: \(settingsBackupConflicts)")
        }

        settingsBackupCapabilities = settingsBackupAccepted
    }

    public func descriptor(for type: BlockchainType) -> BlockchainDescriptor? {
        descriptorsByType[type]
    }

    /// The described blockchains of `family` (`BlockchainDescriptor.family`): registry order, then each plugin's
    /// descriptor order.
    public func blockchainTypes(family: String) -> [BlockchainType] {
        supportedTypes.filter { descriptorsByType[$0]?.family == family }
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

    /// The receive provider of the plugin of `type`; the first registered wins.
    func receiveUI(for type: BlockchainType) -> ReceiveUI? {
        pluginId(for: type).flatMap { receiveUIsByPluginId[$0] }
    }

    /// The token page provider of the plugin of `type`; the first registered wins.
    func tokenPageUI(for type: BlockchainType) -> TokenPageUI? {
        pluginId(for: type).flatMap { tokenPageUIsByPluginId[$0] }
    }

    /// The network settings provider of the plugin of `type`; the first registered wins.
    func networkSettingsUI(for type: BlockchainType) -> NetworkSettingsUI? {
        pluginId(for: type).flatMap { networkSettingsUIsByPluginId[$0] }
    }

    /// The fee settings provider of the plugin of `type`; the first registered wins.
    func feeSettingsUI(for type: BlockchainType) -> FeeSettingsUI? {
        pluginId(for: type).flatMap { feeSettingsUIsByPluginId[$0] }
    }

    /// The resend provider of the plugin of `type`; the first registered wins.
    func resendUI(for type: BlockchainType) -> ResendUI? {
        pluginId(for: type).flatMap { resendUIsByPluginId[$0] }
    }

    /// The pre-swap provider of the plugin of `type`; the first registered wins.
    func preSwapUI(for type: BlockchainType) -> PreSwapUI? {
        pluginId(for: type).flatMap { preSwapUIsByPluginId[$0] }
    }

    /// The Blockchain settings rows: each plugin's provider's rows, in plugin order. Called on the main thread.
    func networkSettingsItems() -> [NetworkSettingsItem] {
        plugins.flatMap { networkSettingsUIsByPluginId[$0.id]?.networkSettingsItems() ?? [] }
    }

    /// The Private Keys rows of the account: each plugin's provider's rows, in plugin order. Called on the main thread.
    func privateKeyItems(account: Account) -> [KeyScreenItem] {
        plugins.flatMap { keyScreensUIsByPluginId[$0.id]?.privateKeyItems(account: account) ?? [] }
    }

    /// The Public Keys rows of the account: each plugin's provider's rows, in plugin order. Called on the main thread.
    func publicKeyItems(account: Account) -> [KeyScreenItem] {
        plugins.flatMap { keyScreensUIsByPluginId[$0.id]?.publicKeyItems(account: account) ?? [] }
    }

    /// The provider asked for a spend step's screen: for a handler that names its blockchain, the provider of the plugin
    /// that owns it, which may have no screen for it; otherwise the first, in registration order, of the plugins' first
    /// providers that has one. Called on the main thread.
    private func spendStepUI(handler: ISpendStepHandler) -> SpendStepUI? {
        if let type = handler.blockchainType {
            return pluginId(for: type).flatMap { spendStepUIsByPluginId[$0] }
        }

        return Self.firstAnswering(spendStepUIs, kind: "SpendStepUI") { $0.hasSpendStepView(handler: handler) }
    }

    /// Whether a provider has a screen for the spend step, without presenting it. Called on the main thread.
    func hasSpendStepView(handler: ISpendStepHandler) -> Bool {
        guard handler.blockchainType != nil else {
            // the walk already asked the provider it found
            return spendStepUI(handler: handler) != nil
        }

        return spendStepUI(handler: handler)?.hasSpendStepView(handler: handler) ?? false
    }

    /// The screen of a spend step from its provider (see `spendStepUI(handler:)`); nil when there is none.
    /// Called on the main thread.
    func spendStepView(handler: ISpendStepHandler, isPresented: Binding<Bool>, onSuccess: @escaping () -> Void) -> AnyView? {
        spendStepUI(handler: handler)?.spendStepView(handler: handler, isPresented: isPresented, onSuccess: onSuccess)
    }

    /// The provider asked for a pre-send handler's settings screen: for a handler that names its blockchain, the
    /// provider of the plugin that owns it, which may have no screen for it; otherwise the first, in registration order,
    /// of the plugins' first providers that has one. Called on the main thread.
    private func preSendSettingsUI(handler: IPreSendHandler) -> PreSendSettingsUI? {
        if let type = handler.blockchainType {
            return pluginId(for: type).flatMap { preSendSettingsUIsByPluginId[$0] }
        }

        return Self.firstAnswering(preSendSettingsUIs, kind: "PreSendSettingsUI") { $0.hasPreSendSettingsView(handler: handler) }
    }

    /// Whether a provider has a settings screen for the pre-send handler, without presenting it. Called on the main
    /// thread.
    func hasPreSendSettingsView(handler: IPreSendHandler) -> Bool {
        guard handler.blockchainType != nil else {
            // the walk already asked the provider it found
            return preSendSettingsUI(handler: handler) != nil
        }

        return preSendSettingsUI(handler: handler)?.hasPreSendSettingsView(handler: handler) ?? false
    }

    /// The settings screen of a pre-send handler from its provider (see `preSendSettingsUI(handler:)`); nil when there
    /// is none. Called on the main thread.
    func preSendSettingsView(handler: IPreSendHandler, onChangeSettings: @escaping () -> Void) -> AnyView? {
        preSendSettingsUI(handler: handler)?.preSendSettingsView(handler: handler, onChangeSettings: onChangeSettings)
    }

    private func pluginId(for type: BlockchainType) -> String? {
        pluginsByType[type]?.id
    }

    public func transactionSummary(record: TransactionRecord) -> TransactionSummary? {
        (pluginsByType[record.source.blockchainType] as? TransactionPresentationCapability)?.summary(record: record)
    }

    /// The actions the plugin of the record's blockchain offers on it, in its order.
    func transactionActions(record: TransactionRecord, adapter: ITransactionsAdapter?) -> [TransactionAction] {
        (pluginsByType[record.source.blockchainType] as? TransactionPresentationCapability)?.transactionActions(record: record, adapter: adapter) ?? []
    }

    /// The public keys to store for the account: those of the core chains among the registered ones, then each plugin's, in
    /// plugin order.
    func publicKeyRequests(account: Account) -> [PublicKeyRequest] {
        var seen = Set<PublicKeyRequest>()
        let requests = CoreKeyRefs.publicKeyRequests(accountType: account.type, blockchainTypes: supportedTypes)
            + signingCapabilities.flatMap { $0.publicKeyRequests(account: account) }

        return requests.filter { seen.insert($0).inserted }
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

    /// The first of `providers` that `answers`. Debug builds also ask the rest and fail an assertion when another one
    /// answers too: a handler that does not name its blockchain must be claimed by one provider only.
    static func firstAnswering<P>(_ providers: [P], kind: String, answers: (P) -> Bool) -> P? {
        guard let index = providers.firstIndex(where: answers) else {
            return nil
        }

        #if DEBUG
            let others = providers[(index + 1)...].filter(answers)

            if !others.isEmpty {
                assertionFailure("Several \(kind) providers answer for one handler: \(([providers[index]] + others).map { String(describing: $0) })")
            }
        #endif

        return providers[index]
    }

    /// `providers` by their plugin's id; the first of a plugin wins.
    static func firstByPluginId<T>(_ providers: [T], pluginId: (T) -> String) -> [String: T] {
        var result = [String: T]()

        for provider in providers where result[pluginId(provider)] == nil {
            result[pluginId(provider)] = provider
        }

        return result
    }

    /// `providers` in order, keeping only the first of each plugin.
    static func firstOfEachPlugin<T>(_ providers: [T], pluginId: (T) -> String) -> [T] {
        var seenIds = Set<String>()
        return providers.filter { seenIds.insert(pluginId($0)).inserted }
    }

    /// Keeps, in order, the providers whose `pluginId` is one of `pluginIds`; the others are the orphans' ids.
    static func resolve(chainUIs: [ChainUI], pluginIds: Set<String>) -> (accepted: [ChainUI], orphans: [String]) {
        var accepted = [ChainUI]()
        var orphans = [String]()

        for chainUI in chainUIs {
            if pluginIds.contains(chainUI.pluginId) {
                accepted.append(chainUI)
            } else {
                orphans.append(chainUI.pluginId)
            }
        }

        return (accepted, orphans)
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
