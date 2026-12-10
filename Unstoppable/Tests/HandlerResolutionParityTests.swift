import Testing
@testable import Unstoppable
@testable import WalletCore

/// Pins what is load-bearing in the handler lists (see `HandlerRegistrations.builtIn`): chain handlers claim
/// disjoint inputs, so their relative order is free; what matters is which handlers are registered and where the
/// generic providers sit.
/// On the main actor: the registry is built with the app's `ChainUI` providers, which belong there.
@MainActor
@Suite(.serialized)
struct HandlerResolutionParityTests {
    private static let leadingSendProviders = [
        "PrivateSendHandlerProvider",
        "CrossPayHandlerProvider",
    ]

    private static let swapSendHandlers = [
        "MultiSwapSendHandler",
        "SplitSwapSendHandler",
    ]

    /// Send handlers that are not chain handlers and are not pinned relative to the swap handlers.
    private static let unanchoredSendHandlers = [
        "TonConnectSendHandler",
    ]

    private static let builtInSendHandlers = [
        "PrivateSendHandlerProvider",
        "CrossPayHandlerProvider",
        "EvmSendHandler",
        "EvmResendHandler",
        "BitcoinResendHandler",
        "BitcoinSendHandler",
        "ZcashSendHandler",
        "ShieldSendHandler",
        "MigrationSendHandler",
        "TronSendHandler",
        "ThorChainSendHandler",
        "TonSendHandler",
        "StellarSendHandler",
        "SolanaSendHandler",
        "XrpSendHandler",
        "NearSendHandler",
        "MoneroSendHandler",
        "ZanoSendHandler",
        "MultiSwapSendHandler",
        "SplitSwapSendHandler",
        "TonConnectSendHandler",
    ]

    private static let builtInPreSendHandlers = [
        "EvmPreSendHandler",
        "BitcoinPreSendHandler",
        "ZcashPreSendHandler",
        "TronPreSendHandler",
        "ThorChainPreSendHandler",
        "TonPreSendHandler",
        "SolanaPreSendHandler",
        "StellarPreSendHandler",
        "XrpPreSendHandler",
        "NearPreSendHandler",
        "MoneroPreSendHandler",
        "ZanoPreSendHandler",
    ]

    private static let builtInTransactionServices = [
        "EvmTransactionService",
        "BitcoinResendTransactionService",
        "UtxoTransactionService",
        "MoneroTransactionService",
        "ZcashTransactionService",
    ]

    private static let builtInSwapBroadcasters = [
        "EvmSwapBroadcaster",
        "UtxoSwapBroadcaster",
        "ZcashSwapBroadcaster",
        "TronSwapBroadcaster",
        "TonSwapBroadcaster",
        "StellarSwapBroadcaster",
        "SolanaSwapBroadcaster",
        "XrpSwapBroadcaster",
        "NearSwapBroadcaster",
        "MoneroSwapBroadcaster",
        "ZanoSwapBroadcaster",
        "ThorChainSwapBroadcaster",
    ]

    private static let builtInNodeNetworkHandlers = [
        "ZcashNodeNetworkHandler",
        "XrpNodeNetworkHandler",
        "NearNodeNetworkHandler",
    ]

    private static let builtInRestoreSettingsHandlers = [
        "BirthdayHeightRestoreSettingsHandler",
        "NearAccountRestoreSettingsHandler",
    ]

    private static let builtInSpendStepHandlers = [
        "ZcashShieldStepHandler",
    ]

    /// Built from a registry, as `Core.init` builds them: the accepted plugins and providers only.
    private var registrations: HandlerRegistrations {
        let registry = BlockchainRegistry(plugins: AppRegistry.plugins(), chainUIs: AppRegistry.chainUIs())
        return HandlerRegistrations.builtIn(plugins: registry.plugins, chainUIs: registry.chainUIs)
    }

    @Test func sendHandlerSet() {
        #expect(sortedNames(registrations.sendHandlers) == Self.builtInSendHandlers.sorted())
    }

    @Test func preSendHandlerSet() {
        #expect(sortedNames(registrations.preSendHandlers) == Self.builtInPreSendHandlers.sorted())
    }

    @Test func transactionServiceSet() {
        #expect(sortedNames(registrations.transactionServices) == Self.builtInTransactionServices.sorted())
    }

    @Test func swapBroadcasterSet() {
        #expect(sortedNames(registrations.swapBroadcasters) == Self.builtInSwapBroadcasters.sorted())
    }

    @Test func nodeNetworkHandlerSet() {
        #expect(sortedNames(registrations.nodeNetworkHandlers) == Self.builtInNodeNetworkHandlers.sorted())
    }

    @Test func restoreSettingsHandlerSet() {
        #expect(sortedNames(registrations.restoreSettingsHandlers) == Self.builtInRestoreSettingsHandlers.sorted())
    }

    @Test func spendStepHandlerSet() {
        #expect(sortedNames(registrations.spendStepHandlers) == Self.builtInSpendStepHandlers.sorted())
    }

    @Test func privateSendAndCrossPayProvidersComeFirst() {
        #expect(Array(names(registrations.sendHandlers).prefix(Self.leadingSendProviders.count)) == Self.leadingSendProviders)
    }

    @Test func swapSendHandlersFollowEveryChainSendHandler() throws {
        let sendNames = names(registrations.sendHandlers)
        let generic = Set(Self.leadingSendProviders + Self.swapSendHandlers + Self.unanchoredSendHandlers)
        let chainIndices = sendNames.indices.filter { !generic.contains(sendNames[$0]) }
        let lastChainIndex = try #require(chainIndices.last)

        for swapHandler in Self.swapSendHandlers {
            let index = try #require(sendNames.firstIndex(of: swapHandler))
            #expect(index > lastChainIndex, "\(swapHandler) precedes \(sendNames[lastChainIndex])")
        }
    }

    @Test func prependedSendProvidersStayInFront() {
        let original = SendHandlerFactory.snapshot()
        defer { SendHandlerFactory.restore(handlers: original.handlers, preSendHandlers: original.preSendHandlers) }

        SendHandlerFactory.restore(handlers: [], preSendHandlers: [])
        let builtIn = registrations
        builtIn.sendHandlers.forEach { SendHandlerFactory.register($0) }
        builtIn.preSendHandlers.forEach { SendHandlerFactory.register($0) }
        SendHandlerFactory.prepend(PrependedSendHandler.self)
        SendHandlerFactory.prepend(PrependedPreSendHandler.self)

        let snapshot = SendHandlerFactory.snapshot()

        #expect(snapshot.handlers.first.map { ObjectIdentifier($0) } == ObjectIdentifier(PrependedSendHandler.self))
        #expect(names(Array(snapshot.handlers.dropFirst())) == names(builtIn.sendHandlers))
        #expect(snapshot.preSendHandlers.first.map { ObjectIdentifier($0) } == ObjectIdentifier(PrependedPreSendHandler.self))
        #expect(names(Array(snapshot.preSendHandlers.dropFirst())) == names(builtIn.preSendHandlers))
    }

    @Test func prependedTransactionServiceStaysInFront() {
        let original = TransactionServiceFactory.snapshot()
        defer { TransactionServiceFactory.restore(original) }

        TransactionServiceFactory.restore([])
        let transactionServices = registrations.transactionServices
        transactionServices.forEach { TransactionServiceFactory.register($0) }
        TransactionServiceFactory.prepend(PrependedTransactionService.self)

        let snapshot = TransactionServiceFactory.snapshot()

        #expect(snapshot.first.map { ObjectIdentifier($0) } == ObjectIdentifier(PrependedTransactionService.self))
        #expect(names(Array(snapshot.dropFirst())) == names(transactionServices))
    }

    private func names(_ types: [Any]) -> [String] {
        types.map { String(describing: $0) }
    }

    private func sortedNames(_ types: [Any]) -> [String] {
        names(types).sorted()
    }
}

private final class PrependedSendHandler: SendHandler {}

private final class PrependedPreSendHandler: PreSendHandler {}

private final class PrependedTransactionService: TransactionService {}
