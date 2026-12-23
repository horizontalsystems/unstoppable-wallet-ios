import Foundation
import GRDB
import Testing
@testable import WalletCore
@testable import WalletZcash

/// The cached balance row across the storage migration that adds the post-quantum columns.
struct ZcashBalanceStorageTests {
    private func makePool() throws -> DatabasePool {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("zcash-balance-storage-tests-\(UUID().uuidString).sqlite").path
        return try DatabasePool(path: path)
    }

    @Test func aRowWrittenBeforeThePostQuantumColumnsKeepsItsValues() throws {
        // the schema as it was before the migration, with a balance cached under it
        let migrator = try ZcashAdapterStorage(dbPool: makePool()).migrator
        let dbPool = try makePool()
        try migrator.migrate(dbPool, upTo: "create ZcashTerminalResubmission")
        try dbPool.write { db in
            try db.execute(
                sql: "INSERT INTO zCashBalanceData (id, full, available, transparent, orchard) VALUES (?, ?, ?, ?, ?)",
                arguments: ["w", "5", "4", "1", "2"]
            )
        }

        let storage = try ZcashAdapterStorage(dbPool: dbPool)
        let data = try #require(try storage.balanceData(id: "w"))

        #expect(data.full == 5)
        #expect(data.available == 4)
        #expect(data.transparent == 1)
        #expect(data.orchard == 2)
        #expect(data.quantumSafe == 0)
        #expect(data.balanceData.total == 6)
    }

    @Test func thePostQuantumBalanceIsStoredAndReadBack() throws {
        let storage = try ZcashAdapterStorage(dbPool: makePool())
        let saved = try ZcashBalanceData(
            id: "w", full: 5, available: 4, transparent: 1, orchard: 0,
            quantumSafeSpendable: 3, quantumSafeChangePending: #require(Decimal(string: "0.5")), quantumSafeValuePending: #require(Decimal(string: "0.25"))
        )
        try storage.save(balanceData: saved)

        let data = try #require(try storage.balanceData(id: "w"))
        #expect(data == saved)
        #expect(data.quantumSafe == Decimal(string: "3.75"))
        #expect(data.balanceData.total == Decimal(string: "9.75"))
    }

    @Test func aChangeOfThePostQuantumBalanceAloneIsAChange() {
        let before = ZcashBalanceData(id: "w", full: 5, available: 4, transparent: 1, orchard: 0)
        let after = ZcashBalanceData(id: "w", full: 5, available: 4, transparent: 1, orchard: 0, quantumSafeValuePending: 1)
        #expect(before != after) // otherwise a received post-quantum coin would not be saved or published
    }
}
