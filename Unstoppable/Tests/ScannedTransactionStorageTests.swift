import Foundation
import GRDB
import Testing
@testable import WalletCore

struct ScannedTransactionStorageTests {
    @Test func markingContactClearsMatchingSpamAcrossNetworksAndKeepsOtherAddresses() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("contact-spam-\(UUID().uuidString).sqlite").path
        let storage = try ScannedTransactionStorage(dbPool: DatabasePool(path: path))
        try storage.save(scannedTransactions: [
            ScannedTransaction(transactionHash: Data([1]), blockchainTypeUid: "ethereum", isSpam: true, spamAddress: "0xAbC"),
            ScannedTransaction(transactionHash: Data([2]), blockchainTypeUid: "ethereum", isSpam: true, spamAddress: "0xabc"),
            ScannedTransaction(transactionHash: Data([3]), blockchainTypeUid: "other-network", isSpam: true, spamAddress: "0xabc"),
            ScannedTransaction(transactionHash: Data([4]), blockchainTypeUid: "ethereum", isSpam: true, spamAddress: "0xdef"),
        ])

        try storage.markNotSpam(addresses: ["0xABC"])

        for hash: UInt8 in [1, 2, 3] {
            let scanned = try storage.findScanned(transactionHash: Data([hash]))
            let row = try #require(scanned)
            #expect(row.isSpam == false)
            #expect(row.spamAddress == nil)
        }
        let otherAddress = try storage.findScanned(transactionHash: Data([4]))
        let clearedAddress = try storage.findScanned(address: "0xabc")
        #expect(otherAddress?.isSpam == true)
        #expect(clearedAddress == nil)
    }

    /// Spam stored without an address is forgotten and its chain rescanned, so it is scored again and
    /// saved with the address; everything else stays
    @Test func spamWithoutAddressIsRescanned() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("spam-rescan-\(UUID().uuidString).sqlite").path
        let dbPool = try DatabasePool(path: path)
        let storage = try ScannedTransactionStorage(dbPool: dbPool)

        // the rows below are what an app without the migration stored; let it run again on them
        try dbPool.write { db in
            try db.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = ?", arguments: ["rescan spam without address"])
        }
        try storage.save(scannedTransactions: [
            ScannedTransaction(transactionHash: Data([1]), blockchainTypeUid: "ethereum", isSpam: true, spamAddress: nil),
            ScannedTransaction(transactionHash: Data([2]), blockchainTypeUid: "ethereum", isSpam: true, spamAddress: "0xabc"),
            ScannedTransaction(transactionHash: Data([3]), blockchainTypeUid: "ethereum", isSpam: false, spamAddress: nil),
            ScannedTransaction(transactionHash: Data([4]), blockchainTypeUid: "tron", isSpam: false, spamAddress: nil),
        ])
        for (blockchainTypeUid, accountUid) in [("ethereum", "a"), ("ethereum", "b"), ("tron", "a")] {
            try storage.save(spamScanState: SpamScanState(blockchainTypeUid: blockchainTypeUid, accountUid: accountUid, lastPaginationData: "page"))
        }
        try storage.save(outgoingAddresses: [OutgoingAddress(address: "0xdef", blockchainTypeUid: "ethereum", accountUid: "a", timestamp: 1, blockHeight: nil)])

        let migrated = try ScannedTransactionStorage(dbPool: dbPool)

        #expect(try migrated.findScanned(transactionHash: Data([1])) == nil)
        for hash: UInt8 in [2, 3, 4] {
            #expect(try migrated.findScanned(transactionHash: Data([hash])) != nil)
        }
        #expect(try migrated.find(blockchainTypeUid: "ethereum", accountUid: "a") == nil)
        #expect(try migrated.find(blockchainTypeUid: "ethereum", accountUid: "b") == nil)
        #expect(try migrated.find(blockchainTypeUid: "tron", accountUid: "a") != nil)
        // the correlation window the rescan scores against stays
        #expect(try migrated.loadOutgoingAddresses(blockchainTypeUid: "ethereum", accountUid: "a", limit: 10).map(\.address) == ["0xdef"])

        // it runs once: a scan state saved after it survives the next launch
        try migrated.save(spamScanState: SpamScanState(blockchainTypeUid: "ethereum", accountUid: "a", lastPaginationData: "rescanned"))
        let relaunched = try ScannedTransactionStorage(dbPool: dbPool)
        #expect(try relaunched.find(blockchainTypeUid: "ethereum", accountUid: "a")?.lastPaginationData == "rescanned")
    }

    @Test func clearedVerdictPersistsWhenContactIsAbsentAfterReload() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("contact-spam-\(UUID().uuidString).sqlite").path
        let storage = try ScannedTransactionStorage(dbPool: DatabasePool(path: path))
        let address = "0xabc"
        try storage.save(scannedTransaction: ScannedTransaction(transactionHash: Data([1]), blockchainTypeUid: "ethereum", isSpam: true, spamAddress: address))

        try storage.markNotSpam(addresses: [address])
        try storage.markNotSpam(addresses: [address])

        let reloaded = try ScannedTransactionStorage(dbPool: DatabasePool(path: path))
        try reloaded.markNotSpam(addresses: [])

        let scanned = try reloaded.findScanned(transactionHash: Data([1]))
        let row = try #require(scanned)
        #expect(row.isSpam == false)
        let clearedAddress = try reloaded.findScanned(address: address)
        #expect(clearedAddress == nil)
    }
}
