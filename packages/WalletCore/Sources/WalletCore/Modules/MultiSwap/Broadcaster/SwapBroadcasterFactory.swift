import MarketKit

public enum SwapBroadcasterFactory {
    private static var types: [ISwapBroadcasterType.Type] = []

    public static func register(_ types: [ISwapBroadcasterType.Type]) {
        Self.types.append(contentsOf: types)
    }

    public static func prepend(_ type: ISwapBroadcasterType.Type) {
        types.insert(type, at: 0)
    }

    public static func broadcaster(blockchainType: BlockchainType, account: Account) throws -> ISwapBroadcaster {
        for type in types {
            if let broadcaster = type.make(blockchainType: blockchainType, account: account) {
                return broadcaster
            }
        }

        throw SwapBroadcasterError.noBroadcaster
    }

    /// test seam: registry is global mutable state
    static func reset() {
        types = []
    }
}

public extension SwapBroadcasterFactory {
    static let unstoppableBroadcasters: [ISwapBroadcasterType.Type] = {
        var broadcasters: [ISwapBroadcasterType.Type] = [
            EvmSwapBroadcaster.self,
            UtxoSwapBroadcaster.self,
        ]
        #if canImport(ZODLSwiftWalletSDK)
            broadcasters.append(ZcashSwapBroadcaster.self)
        #endif
        broadcasters.append(TronSwapBroadcaster.self)
        #if canImport(MoneroKit)
            broadcasters.append(MoneroSwapBroadcaster.self)
        #endif
        broadcasters.append(ThorChainSwapBroadcaster.self)
        return broadcasters
    }()
}
