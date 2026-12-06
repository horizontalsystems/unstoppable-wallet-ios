import MarketKit

public enum SendHandlerFactory {
    private static var providers: [SendHandler.Type] = []
    private static var preSendProviders: [PreSendHandler.Type] = []

    public static func register(_ provider: SendHandler.Type) {
        providers.append(provider)
    }

    public static func register(_ provider: PreSendHandler.Type) {
        preSendProviders.append(provider)
    }

    public static func prepend(_ provider: SendHandler.Type) {
        providers.insert(provider, at: 0)
    }

    public static func prepend(_ provider: PreSendHandler.Type) {
        preSendProviders.insert(provider, at: 0)
    }

    /// Backstop for every send screen: the entry points are gated in the UI, this catches the ones that are not.
    /// It must run before the providers: PrivateSendHandlerProvider/CrossPayHandlerProvider commit an order with the
    /// provider while building their handler, so a later nil would leave that order unpaid.
    static func handler(sendData: SendData) -> ISendHandler? {
        if Core.shared.accountManager.activeAccount?.watchAccount == true {
            return nil
        }

        for provider in providers {
            if let handler = provider.instance(sendData: sendData) {
                return handler
            }
        }

        switch sendData {
        case let .openCryptoPay(payment, entry, inner):
            return OpenCryptoPaySendHandlerFactory.handler(payment: payment, entry: entry, inner: inner)
        default:
            return nil
        }
    }

    public static func preSendHandler(wallet: Wallet, address: ResolvedAddress?) -> IPreSendHandler? {
        if wallet.account.watchAccount {
            return nil
        }

        for provider in preSendProviders {
            if let handler = provider.instance(wallet: wallet, address: address) {
                return handler
            }
        }

        return nil
    }

    /// test seam: registry is global mutable state
    static func snapshot() -> (handlers: [SendHandler.Type], preSendHandlers: [PreSendHandler.Type]) {
        (handlers: providers, preSendHandlers: preSendProviders)
    }

    /// test seam: registry is global mutable state
    static func restore(handlers: [SendHandler.Type], preSendHandlers: [PreSendHandler.Type]) {
        providers = handlers
        preSendProviders = preSendHandlers
    }
}

public extension SendHandlerFactory {
    static let unstoppableHandlers: [SendHandler.Type] = {
        var handlers: [SendHandler.Type] = [
            PrivateSendHandlerProvider.self,
            CrossPayHandlerProvider.self,
            EvmSendHandler.self,
            EvmResendHandler.self,
            BitcoinResendHandler.self,
            BitcoinSendHandler.self,
        ]
        #if canImport(ZODLSwiftWalletSDK)
            handlers += [
                ZcashSendHandler.self,
                ShieldSendHandler.self,
                MigrationSendHandler.self,
            ]
        #endif
        handlers += [
            TronSendHandler.self,
            ThorChainSendHandler.self,
        ]
        #if canImport(MoneroKit)
            handlers.append(MoneroSendHandler.self)
        #endif
        handlers += [
            MultiSwapSendHandler.self,
            SplitSwapSendHandler.self,
        ]
        return handlers
    }()

    static let unstoppablePreSendHandlers: [PreSendHandler.Type] = {
        var handlers: [PreSendHandler.Type] = [
            EvmPreSendHandler.self,
            BitcoinPreSendHandler.self,
        ]
        #if canImport(ZODLSwiftWalletSDK)
            handlers.append(ZcashPreSendHandler.self)
        #endif
        handlers += [
            TronPreSendHandler.self,
            ThorChainPreSendHandler.self,
        ]
        #if canImport(MoneroKit)
            handlers.append(MoneroPreSendHandler.self)
        #endif
        return handlers
    }()
}
