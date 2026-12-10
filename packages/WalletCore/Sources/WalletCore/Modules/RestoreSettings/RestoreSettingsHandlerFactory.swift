import MarketKit

enum RestoreSettingsHandlerFactory {
    /// A registered handler and the blockchains it may be asked about; nil for any.
    struct Entry {
        let handler: RestoreSettingsHandler.Type
        let blockchainTypes: Set<BlockchainType>?
    }

    private static var providers: [Entry] = []

    /// `blockchainTypes`: the only blockchains the handler is asked about (a plugin's or a host's handler is limited to
    /// its plugin's); nil for any. Written once, on the main thread, at launch (`HandlerRegistrations.install`).
    static func register(_ provider: RestoreSettingsHandler.Type, blockchainTypes: Set<BlockchainType>? = nil) {
        providers.append(Entry(handler: provider, blockchainTypes: blockchainTypes))
    }

    static func handler(blockchainType: BlockchainType, accountType: AccountType?) -> IRestoreSettingsHandler? {
        for provider in providers where provider.blockchainTypes?.contains(blockchainType) ?? true {
            if let handler = provider.handler.instance(blockchainType: blockchainType, accountType: accountType) {
                return handler
            }
        }

        return nil
    }

    /// test seam: registry is global mutable state
    static func reset() {
        providers = []
    }
}

extension RestoreSettingsHandlerFactory {
    static let unstoppableHandlers: [RestoreSettingsHandler.Type] = [
        BirthdayHeightRestoreSettingsHandler.self,
    ]
}
