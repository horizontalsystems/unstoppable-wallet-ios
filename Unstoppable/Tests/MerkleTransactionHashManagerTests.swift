import Foundation
import GRDB
import Testing
@testable import WalletCore

struct MerkleTransactionHashManagerTests {
    private let storageKey = "hash"

    /// Waits out the 1 s busy timeout twice: in `handleSent` and in the retry made while the lock is held.
    @Test func hashThatCannotBeSavedStaysProtectedAndIsSavedOnTheNextPass() throws {
        try withMerkleHashStorage { storage, databasePath in
            let manager = MerkleTransactionHashManager(storage: storage, storageKey: storageKey, unsavedHashes: MerkleUnsavedHashes(), logger: nil)
            let hash = Data(repeating: 0xAB, count: 32)

            try withWriteLock(databasePath: databasePath) { release in
                manager.handleSent(hash: hash)

                #expect(try manager.contains(hash: hash))
                #expect(try manager.hashes().map(\.transactionHash) == [hash])

                manager.saveUnsavedHashes()
                #expect(try manager.contains(hash: hash))
                #expect(try !storage.contains(hash: hash))

                try release()
            }

            manager.saveUnsavedHashes()

            #expect(try storage.contains(hash: hash))
            #expect(try manager.hashes().map(\.transactionHash) == [hash])

            manager.handle(toRemove: [MerkleTransactionHash(transactionHash: hash)])
            #expect(try !manager.contains(hash: hash))
            #expect(try manager.hashes().isEmpty)
        }
    }

    @Test func unsavedHashOutlivesItsManager() throws {
        try withMerkleHashStorage { storage, databasePath in
            let unsavedHashes = MerkleUnsavedHashes()
            let hash = Data(repeating: 0xAB, count: 32)

            try withWriteLock(databasePath: databasePath) { release in
                var managerA: MerkleTransactionHashManager? = MerkleTransactionHashManager(storage: storage, storageKey: storageKey, unsavedHashes: unsavedHashes, logger: nil)
                managerA?.handleSent(hash: hash)
                managerA = nil

                let otherKeyManager = MerkleTransactionHashManager(storage: storage, storageKey: "other", unsavedHashes: unsavedHashes, logger: nil)
                #expect(try !otherKeyManager.contains(hash: hash))

                try release()
            }

            let managerB = MerkleTransactionHashManager(storage: storage, storageKey: storageKey, unsavedHashes: unsavedHashes, logger: nil)
            #expect(try managerB.contains(hash: hash))
            #expect(try !storage.contains(hash: hash))

            managerB.saveUnsavedHashes()

            #expect(try storage.contains(hash: hash))
            #expect(unsavedHashes.hashes(key: storageKey).isEmpty)
        }
    }

    /// Holds the write lock from a second connection while `body` runs. `release` commits it early; the lock is always
    /// released and the connection closed when `body` returns.
    private func withWriteLock(databasePath: String, _ body: (_ release: () throws -> Void) throws -> Void) throws {
        var configuration = Configuration()
        configuration.allowsUnsafeTransactions = true // the transaction stays open between two accesses
        let lockingQueue = try DatabaseQueue(path: databasePath, configuration: configuration)

        try lockingQueue.inDatabase { try $0.execute(sql: "BEGIN IMMEDIATE") }
        defer {
            try? lockingQueue.inDatabase { db in
                if db.isInsideTransaction {
                    try db.execute(sql: "COMMIT")
                }
            }
            try? lockingQueue.close()
        }

        try body {
            try lockingQueue.inDatabase { try $0.execute(sql: "COMMIT") }
        }
    }
}
