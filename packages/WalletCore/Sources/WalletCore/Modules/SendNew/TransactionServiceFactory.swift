import MarketKit

public enum TransactionServiceFactory {
    private static var providers: [TransactionService.Type] = []

    public static func register(_ provider: TransactionService.Type) {
        providers.append(provider)
    }

    public static func prepend(_ provider: TransactionService.Type) {
        providers.insert(provider, at: 0)
    }

    static func transactionService(sendData: SendData, baseToken: Token, initialTransactionSettings: InitialTransactionSettings?, feePriority: FeePriority = .standard) -> ITransactionService? {
        for provider in providers {
            if let service = provider.instance(sendData: sendData, baseToken: baseToken, initialTransactionSettings: initialTransactionSettings) {
                (service as? IFeePriorityConfigurable)?.set(feePriority: feePriority)
                return service
            }
        }

        return nil
    }

    /// test seam: registry is global mutable state
    static func snapshot() -> [TransactionService.Type] {
        providers
    }

    /// test seam: registry is global mutable state
    static func restore(_ providers: [TransactionService.Type]) {
        Self.providers = providers
    }
}

public extension TransactionServiceFactory {
    static let unstoppableTransactionServices: [TransactionService.Type] = {
        var services: [TransactionService.Type] = [
            EvmTransactionService.self,
            BitcoinResendTransactionService.self,
            UtxoTransactionService.self,
        ]
        #if canImport(MoneroKit)
            services.append(MoneroTransactionService.self)
        #endif
        #if canImport(ZODLSwiftWalletSDK)
            services.append(ZcashTransactionService.self)
        #endif
        return services
    }()
}
