import MarketKit

/// The single seam through which the built-in handler lists reach the static factories.
/// Called once on the main thread from `Core.initApp`.
struct HandlerRegistrations {
    let sendHandlers: [SendHandler.Type]
    let preSendHandlers: [PreSendHandler.Type]
    let nodeNetworkHandlers: [NodeNetworkHandlerProvider.Type]
    let transactionServices: [TransactionService.Type]
    let swapBroadcasters: [ISwapBroadcasterType.Type]
    /// In priority order. The built-in handlers are asked about any blockchain; a plugin's (`RestoreSettingsCapability`)
    /// and a host's (`RestoreSettingsUI`) only about the blockchains of the plugin they belong to.
    let restoreSettingsEntries: [RestoreSettingsHandlerFactory.Entry]
    let spendStepHandlers: [SpendStepHandler.Type]
    /// Not installed by `install(blockchainTypes:)`: the OpenCryptoPay broadcaster factory is an instance, which
    /// `Core.init` builds with these.
    let openCryptoPayBroadcasters: [IOpenCryptoPayBroadcasterType.Type]

    /// The legacy lists with the plugins' handlers, in `plugins` order. Chain handlers claim disjoint inputs
    /// (each matches only its own `SendData` case, adapter type or blockchain type), so only the generic
    /// providers' positions are load-bearing: plugin send handlers go in front of the generic swap handlers,
    /// which must follow every chain send handler; pre-send handlers, transaction services, swap broadcasters, spend-step
    /// handlers and OpenCryptoPay broadcasters are all chain-specific, so plugin ones are appended. A send, pre-send,
    /// transaction-service or swap-broadcaster provider the app prepends after `Core.initApp` still precedes everything.
    /// Restore settings handlers: the built-in ones (any blockchain), then the plugins' and then the host's
    /// (`RestoreSettingsUI`, in `chainUIs` order), each asked only about its own plugin's blockchains. Their factory has
    /// no prepend: it is written once, on the main thread, at launch.
    static func builtIn(plugins: [BlockchainPlugin], chainUIs: [ChainUI] = []) -> HandlerRegistrations {
        let send = plugins.compactMap { $0 as? SendCapability }
        let restoreSettings = plugins.compactMap { $0 as? RestoreSettingsCapability }
        let networkSettings = plugins.compactMap { $0 as? NetworkSettingsCapability }
        let swap = plugins.compactMap { $0 as? SwapCapability }
        let payment = plugins.compactMap { $0 as? PaymentCapability }
        let pluginEntries = restoreSettings.flatMap { capability in
            scoped(capability.restoreSettingsHandlers, toPluginId: capability.id, plugins: plugins)
        }
        let hostEntries = chainUIs.compactMap { $0 as? RestoreSettingsUI }.flatMap { provider in
            scoped(provider.restoreSettingsHandlers, toPluginId: provider.pluginId, plugins: plugins)
        }

        return HandlerRegistrations(
            sendHandlers: inserting(send.flatMap(\.sendHandlers), into: SendHandlerFactory.unstoppableHandlers, before: { $0 == MultiSwapSendHandler.self }),
            preSendHandlers: SendHandlerFactory.unstoppablePreSendHandlers + send.flatMap(\.preSendHandlers),
            nodeNetworkHandlers: NodeNetworkHandlerFactory.unstoppableHandlers + networkSettings.flatMap(\.nodeNetworkHandlers),
            transactionServices: TransactionServiceFactory.unstoppableTransactionServices + send.flatMap(\.transactionServices),
            swapBroadcasters: SwapBroadcasterFactory.unstoppableBroadcasters + swap.flatMap(\.swapBroadcasters),
            restoreSettingsEntries: RestoreSettingsHandlerFactory.unstoppableHandlers.map { RestoreSettingsHandlerFactory.Entry(handler: $0, blockchainTypes: nil) }
                + pluginEntries + hostEntries,
            spendStepHandlers: SpendStepHandlerFactory.unstoppableHandlers + send.flatMap(\.spendStepHandlers),
            openCryptoPayBroadcasters: OpenCryptoPayBroadcasterFactory.unstoppableBroadcasters + payment.flatMap(\.openCryptoPayBroadcasters)
        )
    }

    /// `blockchainTypes`: the registry's, which a debug build checks the restore settings handlers against.
    func install(blockchainTypes: [BlockchainType]) {
        assertUniqueRestoreSettingsHandlers(blockchainTypes: blockchainTypes)

        sendHandlers.forEach { SendHandlerFactory.register($0) }
        preSendHandlers.forEach { SendHandlerFactory.register($0) }
        nodeNetworkHandlers.forEach { NodeNetworkHandlerFactory.register($0) }
        transactionServices.forEach { TransactionServiceFactory.register($0) }
        SwapBroadcasterFactory.register(swapBroadcasters)
        restoreSettingsEntries.forEach { RestoreSettingsHandlerFactory.register($0.handler, blockchainTypes: $0.blockchainTypes) }
        spendStepHandlers.forEach { SpendStepHandlerFactory.register($0) }
    }

    /// Debug only: the factory takes the first handler that answers, so a second handler that claims the same
    /// blockchain would silently never run (or, registered earlier, take over another chain's restore prompt).
    /// Checks the registry's blockchains only (`registry.supportedTypes`): a scoped handler is only ever asked about
    /// its plugin's blockchains, which are all among them, so this covers every clash one can cause.
    /// Asked with no account type, which keeps it cheap and free of key material; handlers that answer only for a
    /// given account type (the NEAR account picker) are not checked.
    private func assertUniqueRestoreSettingsHandlers(blockchainTypes: [BlockchainType]) {
        #if DEBUG
            for blockchainType in blockchainTypes {
                let claiming = restoreSettingsEntries.filter { entry in
                    (entry.blockchainTypes?.contains(blockchainType) ?? true)
                        && entry.handler.instance(blockchainType: blockchainType, accountType: nil) != nil
                }

                if claiming.count > 1 {
                    assertionFailure("Several restore settings handlers claim \(blockchainType.uid): \(claiming.map { String(describing: $0.handler) })")
                }
            }
        #endif
    }

    /// `handlers`, each asked only about the blockchains the plugin `pluginId` describes.
    private static func scoped(_ handlers: [RestoreSettingsHandler.Type], toPluginId pluginId: String, plugins: [BlockchainPlugin]) -> [RestoreSettingsHandlerFactory.Entry] {
        let blockchainTypes = Set(plugins.first { $0.id == pluginId }?.descriptors.map(\.type) ?? [])
        return handlers.map { RestoreSettingsHandlerFactory.Entry(handler: $0, blockchainTypes: blockchainTypes) }
    }

    /// The restore settings handlers in priority order, without their scopes.
    var restoreSettingsHandlers: [RestoreSettingsHandler.Type] {
        restoreSettingsEntries.map(\.handler)
    }

    /// `contributions` placed in front of the first element `isAnchor` accepts, or appended when none does.
    private static func inserting<T>(_ contributions: [T], into list: [T], before isAnchor: (T) -> Bool) -> [T] {
        guard let index = list.firstIndex(where: isAnchor) else {
            assertionFailure("HandlerRegistrations: anchor not found, contributions appended")
            return list + contributions
        }

        var result = list
        result.insert(contentsOf: contributions, at: index)
        return result
    }
}
