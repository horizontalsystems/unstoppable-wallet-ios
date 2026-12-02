import Foundation
import SolanaKit
import WalletCore

class SolanaRpcSourceManager {
    /// The key the selected source's name has always been stored under (shared with the EVM sync source setting).
    private static let rpcSourceKey = "evm-sync-source"

    private let blockchainSettingsStorage: BlockchainSettingsStorage
    private let alchemyApiKeys: [String]

    init(blockchainSettingsStorage: BlockchainSettingsStorage, alchemyApiKeys: [String]) {
        self.blockchainSettingsStorage = blockchainSettingsStorage
        self.alchemyApiKeys = alchemyApiKeys
    }

    var allRpcSources: [SolanaKit.RpcSource] {
        var sources = [SolanaKit.RpcSource]()
        let apiKeys = alchemyApiKeys
        if !apiKeys.isEmpty {
            sources.append(.alchemy(apiKeys: apiKeys))
        }
        sources.append(.mainnetBeta())
        return sources
    }

    var rpcSource: SolanaKit.RpcSource {
        let savedName = blockchainSettingsStorage.value(blockchainType: .solana, key: Self.rpcSourceKey)
        return allRpcSources.first { $0.name == savedName } ?? allRpcSources[0]
    }
}
