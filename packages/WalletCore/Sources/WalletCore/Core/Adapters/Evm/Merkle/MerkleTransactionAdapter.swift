import EvmKit
import Foundation
import GRDB
import HsToolKit
import MarketKit

class MerkleTransactionAdapter {
    static let blockchainPath: [Chain: String] = [
        .ethereum: "eth",
        .binanceSmartChain: "bsc",
        .base: "base",
    ]

    static let baseUrl: URL = .init(string: "https://mempool.merkle.io/rpc/")!
    static let sourceTag = "unstoppable-wallet-ios"
    static let protectedKey = "protected"

    let merkleTransactionHashManager: MerkleTransactionHashManager
    let blockchain: MerkleRpcBlockchain
    let syncer: MerkleTransactionSyncer

    let transactionManager: TransactionManager

    /// Returns nil for a chain that Merkle does not support, and throws if the storage cannot be opened.
    init?(transactionManager: TransactionManager, address: EvmKit.Address, chain: Chain, walletId: String, logger: Logger?) throws {
        guard let blockchainPath = Self.blockchainPath[chain] else {
            return nil
        }

        self.transactionManager = transactionManager

        let url = Self.baseUrl.appending(path: blockchainPath).appending(path: AppConfig.merkleApiPath)
        let rpcProvider = NodeApiProvider(
            networkManager: Core.shared.networkManager,
            urls: [url],
            auth: nil
        )

        let rpcSyncer = ApiRpcSyncer(
            rpcApiProvider: rpcProvider,
            reachabilityManager: Core.shared.reachabilityManager,
            syncInterval: chain.syncInterval
        )

        let transactionBuilder = TransactionBuilder(chain: chain, address: address)

        let storageName = "hash-\(walletId)-\(chain.id)"
        let merkleTransactionHashStorage = try MerkleTransactionHashStorage(databaseDirectoryUrl: Self.dataDirectoryUrl(), databaseFileName: storageName)

        merkleTransactionHashManager = MerkleTransactionHashManager(storage: merkleTransactionHashStorage, storageKey: storageName, logger: logger)

        blockchain = MerkleRpcBlockchain(
            address: address,
            manager: merkleTransactionHashManager,
            syncer: rpcSyncer,
            transactionBuilder: transactionBuilder,
            logger: logger
        )

        syncer = MerkleTransactionSyncer(
            manager: merkleTransactionHashManager,
            blockchain: blockchain,
            logger: logger
        )

        syncer.transactionFetcher = transactionManager
    }
}

extension MerkleTransactionAdapter {
    func send(rawTransaction: RawTransaction, signature: Signature) async throws -> FullTransaction {
        let transaction = try await blockchain.send(rawTransaction: rawTransaction, signature: signature, sourceTag: Self.sourceTag)
        return transactionManager.handleSent(transaction: transaction)
    }

    func cancel(hash: Data) async throws -> Bool {
        try await blockchain.cancel(hash: hash)
    }
}

extension MerkleTransactionAdapter {
    private static func dataDirectoryUrl() throws -> URL {
        let fileManager = FileManager.default

        let url = try fileManager
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("merkle-mev-protection", isDirectory: true)

        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)

        return url
    }

    static func isProtected(transaction: FullTransaction) -> Bool {
        (transaction.extra[protectedKey] as? Bool) ?? false
    }

    static func allowProtection(blockchainTypeIn: BlockchainType, blockchainTypeOut: BlockchainType) -> Bool {
        guard blockchainTypeIn == blockchainTypeOut, let chain = try? Core.shared.evmBlockchainManager.chain(blockchainType: blockchainTypeIn) else {
            return false
        }

        return blockchainPath[chain] != nil
    }
}

protocol ITransactionFetcher: AnyObject {
    func fullTransaction(hash: Data) throws -> FullTransaction?
}

extension TransactionManager: ITransactionFetcher {}
