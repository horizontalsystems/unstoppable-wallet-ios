import Foundation
import GRDB
import Testing
@testable import WalletCore

struct MerkleTransactionHashStorageTests {
    @Test func unopenablePathThrows() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)

        #expect(throws: (any Error).self) {
            try MerkleTransactionHashStorage(databaseDirectoryUrl: directory, databaseFileName: "hash")
        }
    }

    @Test func unreadableRowDoesNotHideTheOthers() throws {
        try withMerkleHashStorage { storage, databasePath in
            let stored = Data(repeating: 0xAB, count: 32)
            try storage.save(hash: MerkleTransactionHash(transactionHash: stored))

            try executeOnMerkleHashDatabase(sql: "INSERT INTO \(MerkleTransactionHash.databaseTableName) VALUES (NULL), (5)", databasePath: databasePath)

            let result = try storage.hashes()
            #expect(result.hashes.map(\.transactionHash) == [stored])
            #expect(result.skippedCount == 2)
            #expect(try storage.contains(hash: stored))
            #expect(try !storage.contains(hash: Data(repeating: 0xCD, count: 32)))
        }
    }
}
