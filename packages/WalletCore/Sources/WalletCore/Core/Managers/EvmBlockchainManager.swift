import EvmKit
import Foundation
import HsToolKit
import MarketKit

public class EvmBlockchainManager {
    static let blockchainTypes: [BlockchainType] = [
        .ethereum,
        .binanceSmartChain,
        .polygon,
        .avalanche,
        .optimism,
        .arbitrumOne,
        .gnosis,
        .fantom,
        .base,
        .zkSync,
        .robinhood,
        .arc,
    ]

    private let syncSourceManager: EvmSyncSourceManager
    private let testNetManager: TestNetManager
    private let marketKit: MarketKit.Kit
    private let accountManagerFactory: EvmAccountManagerFactory
    private let signingKeys: AccountSigningKeys

    let allBlockchains: [Blockchain]

    private var evmKitManagerMap = [BlockchainType: EvmKitManager]()
    private var evmAccountManagerMap = [BlockchainType: EvmAccountManager]()

    private let queue = DispatchQueue(label: "\(AppConfig.label).evm_blockchain_manager", qos: .userInitiated)

    public init(syncSourceManager: EvmSyncSourceManager, testNetManager: TestNetManager, marketKit: MarketKit.Kit, accountManagerFactory: EvmAccountManagerFactory, signingKeys: AccountSigningKeys) {
        self.syncSourceManager = syncSourceManager
        self.testNetManager = testNetManager
        self.marketKit = marketKit
        self.accountManagerFactory = accountManagerFactory
        self.signingKeys = signingKeys

        do {
            allBlockchains = try marketKit.blockchains(uids: Self.blockchainTypes.map(\.uid))
        } catch {
            allBlockchains = []
        }
    }

    private func evmManagers(blockchainType: BlockchainType) throws -> (EvmKitManager, EvmAccountManager) {
        try queue.sync {
            if let evmKitManager = evmKitManagerMap[blockchainType], let evmAccountManager = evmAccountManagerMap[blockchainType] {
                return (evmKitManager, evmAccountManager)
            }

            let evmKitManager = try EvmKitManager(blockchainType: blockchainType, chain: chain(blockchainType: blockchainType), syncSourceManager: syncSourceManager, signingKeys: signingKeys)
            let evmAccountManager = accountManagerFactory.evmAccountManager(blockchainType: blockchainType, evmKitManager: evmKitManager)

            evmKitManagerMap[blockchainType] = evmKitManager
            evmAccountManagerMap[blockchainType] = evmAccountManager

            return (evmKitManager, evmAccountManager)
        }
    }
}

extension EvmBlockchainManager {
    public func blockchain(chainId: Int) -> Blockchain? {
        allBlockchains.first(where: { (try? chain(blockchainType: $0.type).id) == chainId })
    }

    func blockchain(token: Token) -> Blockchain? {
        allBlockchains.first(where: { token.blockchain == $0 })
    }

    func blockchain(type: BlockchainType) -> Blockchain? {
        allBlockchains.first(where: { $0.type == type })
    }

    func chain(chainId: Int) -> Chain? {
        blockchain(chainId: chainId).flatMap { try? chain(blockchainType: $0.type) }
    }

    public func chain(blockchainType: BlockchainType) throws -> Chain {
        switch blockchainType {
        case .ethereum:
            if testNetManager.testNetEnabled {
                return .ethereumSepolia
            } else {
                return .ethereum
            }
        case .binanceSmartChain:
            if testNetManager.testNetEnabled {
                return Chain(
                    id: 97,
                    coinType: 1,
                    syncInterval: 15,
                    isEIP1559Supported: false
                )
            } else {
                return .binanceSmartChain
            }
        case .polygon: return .polygon
        case .avalanche: return .avalanche
        case .optimism: return .optimism
        case .arbitrumOne: return .arbitrumOne
        case .gnosis: return .gnosis
        case .fantom: return .fantom
        case .base: return .base
        case .zkSync: return .zkSync
        case .robinhood: return .robinhood
        case .arc: return .arc
        default: throw ChainError.unsupportedBlockchain
        }
    }

    func baseToken(blockchainType: BlockchainType) -> Token? {
        let query = TokenQuery(blockchainType: blockchainType, tokenType: .native)
        return try? marketKit.token(query: query)
    }

    public func evmKitManager(blockchainType: BlockchainType) throws -> EvmKitManager {
        try evmManagers(blockchainType: blockchainType).0
    }

    func evmAccountManager(blockchainType: BlockchainType) throws -> EvmAccountManager {
        try evmManagers(blockchainType: blockchainType).1
    }

    func kitWrapper(chainId: Int, account: Account) -> EvmKitWrapper? {
        guard let blockchainType = blockchain(chainId: chainId)?.type else {
            return nil
        }

        return try? evmKitManager(blockchainType: blockchainType).evmKitWrapper(account: account, blockchainType: blockchainType)
    }
}

extension EvmBlockchainManager {
    enum ChainError: Error {
        case unsupportedBlockchain
    }
}
