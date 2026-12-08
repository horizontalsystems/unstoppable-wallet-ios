import Foundation
import HsToolKit

class MerkleTransactionHashManager {
    private let storage: MerkleTransactionHashStorage
    private let logger: Logger?

    /// Guards `_hasMerkleTransactions`. A write sets it only after it commits, and a negative value is cached only by a read
    /// made under the lock, so a concurrent save is never hidden by a stale `false`.
    private let lock = NSLock()
    private var _hasMerkleTransactions: Bool?

    func hasMerkleTransactions() -> Bool {
        lock.withLock {
            if let hasTxs = _hasMerkleTransactions {
                return hasTxs
            }

            do {
                let hashes = try storage.hashes()
                let hasTxs = !hashes.isEmpty
                _hasMerkleTransactions = hasTxs

                return hasTxs
            } catch {
                logger?.log(level: .debug, message: "Can't Parse hashes, returns false")
                return false
            }
        }
    }

    init(storage: MerkleTransactionHashStorage, logger: Logger?) {
        self.storage = storage
        self.logger = logger
    }
}

extension MerkleTransactionHashManager {
    func hashes() throws -> [MerkleTransactionHash] {
        try storage.hashes()
    }

    func save(hash: MerkleTransactionHash) throws {
        try storage.save(hash: hash)
        lock.withLock { _hasMerkleTransactions = true }
    }

    /// Deletes the hash rows a sync pass is done with
    func handle(toRemove: [MerkleTransactionHash]) {
        guard !toRemove.isEmpty else {
            return
        }

        do {
            let remainingCount = try storage.remove(toRemove)

            logger?.log(level: .debug, message: "Hashes left: \(remainingCount)")
            // A save may have committed after the count was taken, so an empty result is not cached: the next check re-reads
            lock.withLock { _hasMerkleTransactions = remainingCount > 0 ? true : nil }
        } catch {
            logger?.log(level: .error, message: "Can't remove hashes, do nothing: \(error)")
        }
    }
}
