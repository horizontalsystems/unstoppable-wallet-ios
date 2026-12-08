import Alamofire
import BigInt
import Combine
import EvmKit
import Foundation
import HsExtensions
import HsToolKit

class MerkleTransactionSyncer {
    private let manager: MerkleTransactionHashManager
    private let blockchain: MerkleRpcBlockchain
    private let logger: Logger?

    init(manager: MerkleTransactionHashManager, blockchain: MerkleRpcBlockchain, logger: Logger?) {
        self.manager = manager
        self.blockchain = blockchain
        self.logger = logger
    }

    weak var transactionFetcher: ITransactionFetcher?

    private static func convert(tx: RpcTransaction) -> Transaction {
        Transaction(
            hash: tx.hash,
            timestamp: 0,
            isFailed: false,
            blockNumber: tx.blockNumber,
            transactionIndex: tx.transactionIndex,
            from: tx.from,
            to: tx.to,
            value: tx.value,
            input: tx.input,
            nonce: tx.nonce,
            gasPrice: tx.gasPrice,
            maxFeePerGas: tx.maxFeePerGas,
            maxPriorityFeePerGas: tx.maxPriorityFeePerGas,
            gasLimit: tx.gasLimit,
            gasUsed: 0,
            replacedWith: nil
        )
    }

    private static func fail(tx: Transaction) -> Transaction {
        Transaction(
            hash: tx.hash,
            timestamp: tx.timestamp,
            isFailed: true,
            blockNumber: tx.blockNumber,
            transactionIndex: tx.transactionIndex,
            from: tx.from,
            to: tx.to,
            value: tx.value,
            input: tx.input,
            nonce: tx.nonce,
            gasPrice: tx.gasPrice,
            maxFeePerGas: tx.maxFeePerGas,
            maxPriorityFeePerGas: tx.maxPriorityFeePerGas,
            gasLimit: tx.gasLimit,
            gasUsed: tx.gasUsed,
            replacedWith: tx.replacedWith
        )
    }

    private func handleTransaction(hash: MerkleTransactionHash) async throws -> HandleTransactionResult {
        let merkleTransaction = try await blockchain.transaction(transactionHash: hash.transactionHash).map { Self.convert(tx: $0) }

        let result = Self.result(
            merkleTransaction: merkleTransaction,
            localTransaction: { transactionFetcher?.fullTransaction(hash: hash.transactionHash)?.transaction }
        )

        if case .fail = result {
            logger?.log(level: .debug, message: "Did Fail transaction with \(hash.transactionHash.hs.hexString)")
        }

        return result
    }

    /// Whether the lookup failed because Merkle could not be reached or is down, rather than because of this hash. EvmKit's
    /// `NodeApiProvider` passes on HsToolKit's errors: a request without an HTTP response arrives as Alamofire's `AFError`
    /// wrapping a `URLError` (timeout, no connection, DNS, TLS), an HTTP error status as `NetworkManager.ResponseError`
    static func isTransportFailure(_ error: Error) -> Bool {
        if error is URLError {
            return true
        }

        if let afError = error as? AFError {
            return afError.underlyingError is URLError
        }

        if let responseError = error as? NetworkManager.ResponseError, let statusCode = responseError.statusCode {
            return statusCode >= 500 || statusCode == 429 || statusCode == 408
        }

        return false
    }

    static func result(merkleTransaction: Transaction?, localTransaction: () -> Transaction?) -> HandleTransactionResult {
        if let merkleTransaction {
            return .update(merkleTransaction)
        }

        // Merkle does not return the transaction: it was cancelled, unless it is already mined. EvmKit keeps a failed mark,
        // so a mined one is never marked failed on a lookup miss; only its hash is cleared
        if let tx = localTransaction(), tx.blockNumber == nil {
            return .fail(fail(tx: tx))
        }

        // no pending tx in Db, just clear hash
        return .remove
    }
}

extension MerkleTransactionSyncer: ITransactionSyncer {
    func transactions() async throws -> ([Transaction], Bool) {
        guard manager.hasMerkleTransactions(),
              let hashes = try? manager.hashes()
        else {
            return ([], false)
        }

        var failedTransactions: [Transaction] = []
        var toRemove: [MerkleTransactionHash] = []

        for hash in hashes {
            try Task.checkCancellation()

            let transactionResult: HandleTransactionResult

            do {
                transactionResult = try await handleTransaction(hash: hash)
            } catch {
                // A cancelled pass is dropped as a whole: nothing is removed and EvmKit gets no partial result
                if error is CancellationError || Task.isCancelled {
                    throw CancellationError()
                }

                // A failed lookup must not fail the other syncers' results; its hash keeps its row until a later pass.
                // The error itself is not logged: a transport error's description can carry the Merkle URL, which holds the API key
                logger?.log(level: .error, message: "Can't check transaction with \(hash.transactionHash.hs.hexString): \(type(of: error))")

                // Lookups run one after another, so during a Merkle outage each remaining hash would cost another timeout and
                // hold up the whole sync: on a transport failure the pass stops here and the hashes already looked up are
                // handled below. Any other error (an undecodable reply, a JSON-RPC error) belongs to this hash only; hashes
                // come in a stable order, so stopping on it would keep every later hash from ever being checked
                if Self.isTransportFailure(error) {
                    break
                }

                continue
            }

            if case let .fail(tx) = transactionResult {
                failedTransactions.append(tx)
            }

            if transactionResult.removesHash {
                toRemove.append(hash)
            }
        }

        try Task.checkCancellation()
        manager.handle(toRemove: toRemove)

        // we need to update only failed transactions
        return (failedTransactions, false)
    }
}

extension MerkleTransactionSyncer: IExtraDecorator {
    func extra(hash: Data) -> [String: Any] {
        logger?.log(level: .debug, message: "Ask about MEV protection! \(hash.hs.hexString)")

        guard manager.hasMerkleTransactions() else {
            return [:]
        }

        // if db has one of internal tx hashes, it's protected transaction
        do {
            let hashes = try manager.hashes()

            guard hashes.map(\.transactionHash).contains(hash) else {
                return [:]
            }
            logger?.log(level: .debug, message: "Set -Protected- for tx with \(hash.hs.hexString)")
            return [MerkleTransactionAdapter.protectedKey: true]
        } catch {
            return [:]
        }
    }
}

extension MerkleTransactionSyncer {
    enum HandleTransactionResult {
        case update(Transaction)
        case fail(Transaction)
        case remove

        /// A returned transaction keeps its hash until it is mined; a failed transaction and a cleared hash lose theirs
        var removesHash: Bool {
            switch self {
            case let .update(tx): return tx.blockNumber != nil
            case .fail, .remove: return true
            }
        }
    }
}
