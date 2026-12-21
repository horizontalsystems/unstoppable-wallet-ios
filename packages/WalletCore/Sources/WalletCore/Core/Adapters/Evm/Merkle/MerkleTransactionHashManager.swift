import Foundation
import HsToolKit

/// Rows are not cached: after an RPC source change a manager of the previous kit may still save a hash into the same file,
/// and the manager of the new kit must see it. A read of the table, which is empty most of the time, is cheap.
class MerkleTransactionHashManager {
    private let storage: MerkleTransactionHashStorage
    private let storageKey: String
    private let unsavedHashes: MerkleUnsavedHashes
    private let logger: Logger?

    /// `storageKey` identifies the hash storage, so kits created later for the same wallet and chain share its unsaved hashes.
    init(storage: MerkleTransactionHashStorage, storageKey: String, unsavedHashes: MerkleUnsavedHashes = .shared, logger: Logger?) {
        self.storage = storage
        self.storageKey = storageKey
        self.unsavedHashes = unsavedHashes
        self.logger = logger
    }
}

extension MerkleTransactionHashManager {
    /// The stored hashes, then the ones that could not be saved yet in a stable order.
    func hashes() throws -> [MerkleTransactionHash] {
        let unsaved = unsavedHashes.hashes(key: storageKey)
        let stored: [MerkleTransactionHash]

        do {
            let result = try storage.hashes()

            if result.skippedCount > 0 {
                logger?.log(level: .error, message: "Skipped \(result.skippedCount) unreadable hash rows")
            }

            stored = result.hashes
        } catch {
            guard !unsaved.isEmpty else {
                throw error
            }

            logger?.log(level: .error, message: "Can't read hashes, using unsaved ones only: \(error.storageLogDescription)")
            stored = []
        }

        let storedSet = Set(stored.map(\.transactionHash))
        let unsavedOnly = unsaved.subtracting(storedSet).sorted { $0.lexicographicallyPrecedes($1) }
        return stored + unsavedOnly.map { MerkleTransactionHash(transactionHash: $0) }
    }

    func contains(hash: Data) throws -> Bool {
        if unsavedHashes.contains(hash: hash, key: storageKey) {
            return true
        }

        return try storage.contains(hash: hash)
    }

    /// Called after Merkle has accepted the transaction, so it does not throw: a hash that cannot be saved is kept in memory
    /// and saved again on each sync pass. It is lost on an app restart, see `MerkleUnsavedHashes`.
    func handleSent(hash: Data) {
        do {
            try storage.save(hash: MerkleTransactionHash(transactionHash: hash))
        } catch {
            unsavedHashes.insert(hash: hash, key: storageKey)
            logger?.log(level: .error, message: "Can't save hash, kept in memory: \(error.storageLogDescription)")
        }
    }

    /// Saves the hashes that could not be saved before. A hash leaves the memory only after its save succeeds.
    func saveUnsavedHashes() {
        let unsaved = unsavedHashes.hashes(key: storageKey)

        for hash in unsaved {
            do {
                try storage.save(hash: MerkleTransactionHash(transactionHash: hash))
                unsavedHashes.remove(hashes: [hash], key: storageKey)
            } catch {
                logger?.log(level: .error, message: "Can't save hash again: \(error.storageLogDescription)")
                return
            }
        }
    }

    /// Deletes the hash rows a sync pass is done with
    func handle(toRemove: [MerkleTransactionHash]) {
        guard !toRemove.isEmpty else {
            return
        }

        unsavedHashes.remove(hashes: toRemove.map(\.transactionHash), key: storageKey)

        do {
            let remainingCount = try storage.remove(toRemove)
            logger?.log(level: .debug, message: "Hashes left: \(remainingCount)")
        } catch {
            logger?.log(level: .error, message: "Can't remove hashes, do nothing: \(error.storageLogDescription)")
        }
    }
}
