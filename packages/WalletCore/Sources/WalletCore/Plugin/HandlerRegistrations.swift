/// The single seam through which the built-in handler lists reach the static factories.
/// Called once on the launch thread from `Core.initApp`.
struct HandlerRegistrations {
    let sendHandlers: [SendHandler.Type]
    let preSendHandlers: [PreSendHandler.Type]
    let nodeNetworkHandlers: [NodeNetworkHandlerProvider.Type]
    let transactionServices: [TransactionService.Type]
    let swapBroadcasters: [ISwapBroadcasterType.Type]
    let restoreSettingsHandlers: [RestoreSettingsHandler.Type]
    let spendStepHandlers: [SpendStepHandler.Type]
    /// Not installed by `install()`: the OpenCryptoPay broadcaster factory is an instance, which `Core.init` builds
    /// with these.
    let openCryptoPayBroadcasters: [IOpenCryptoPayBroadcasterType.Type]

    /// The legacy lists with the plugins' handlers, in `plugins` order. Chain handlers claim disjoint inputs
    /// (each matches only its own `SendData` case, adapter type or blockchain type), so only the generic
    /// providers' positions are load-bearing: plugin send handlers go in front of the generic swap handlers,
    /// which must follow every chain send handler; pre-send handlers, transaction services, swap broadcasters, spend-step
    /// handlers and OpenCryptoPay broadcasters are all chain-specific, so plugin ones are appended. A provider the app prepends after
    /// `Core.initApp` still precedes everything.
    static func builtIn(plugins: [BlockchainPlugin]) -> HandlerRegistrations {
        let send = plugins.compactMap { $0 as? SendCapability }
        let restoreSettings = plugins.compactMap { $0 as? RestoreSettingsCapability }
        let networkSettings = plugins.compactMap { $0 as? NetworkSettingsCapability }
        let swap = plugins.compactMap { $0 as? SwapCapability }
        let payment = plugins.compactMap { $0 as? PaymentCapability }

        return HandlerRegistrations(
            sendHandlers: inserting(send.flatMap(\.sendHandlers), into: SendHandlerFactory.unstoppableHandlers, before: { $0 == MultiSwapSendHandler.self }),
            preSendHandlers: SendHandlerFactory.unstoppablePreSendHandlers + send.flatMap(\.preSendHandlers),
            nodeNetworkHandlers: NodeNetworkHandlerFactory.unstoppableHandlers + networkSettings.flatMap(\.nodeNetworkHandlers),
            transactionServices: TransactionServiceFactory.unstoppableTransactionServices + send.flatMap(\.transactionServices),
            swapBroadcasters: SwapBroadcasterFactory.unstoppableBroadcasters + swap.flatMap(\.swapBroadcasters),
            restoreSettingsHandlers: RestoreSettingsHandlerFactory.unstoppableHandlers + restoreSettings.flatMap(\.restoreSettingsHandlers),
            spendStepHandlers: SpendStepHandlerFactory.unstoppableHandlers + send.flatMap(\.spendStepHandlers),
            openCryptoPayBroadcasters: OpenCryptoPayBroadcasterFactory.unstoppableBroadcasters + payment.flatMap(\.openCryptoPayBroadcasters)
        )
    }

    func install() {
        sendHandlers.forEach { SendHandlerFactory.register($0) }
        preSendHandlers.forEach { SendHandlerFactory.register($0) }
        nodeNetworkHandlers.forEach { NodeNetworkHandlerFactory.register($0) }
        transactionServices.forEach { TransactionServiceFactory.register($0) }
        SwapBroadcasterFactory.register(swapBroadcasters)
        restoreSettingsHandlers.forEach { RestoreSettingsHandlerFactory.register($0) }
        spendStepHandlers.forEach { SpendStepHandlerFactory.register($0) }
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
