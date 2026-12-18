import Foundation
import KeychainAccess
import Testing
@testable import WalletCore

/// Keep these tests in the serialized suite that owns the first-launch defaults.
extension SecureStorageUnavailableTests {
    @Test func malformedTronAddressDoesNotHideOtherAccounts() throws {
        let env = try Env()
        let ids = ["valid", "bad", "locked"]
        let records = ids.map { id in
            AccountRecord(id: id, level: 0, name: id, type: "tronAddress", origin: "restored", backedUp: true, fileBackedUp: false, wordsKey: nil, saltKey: nil, dataKey: "tronAddress_\(id)_data", bip39Compliant: nil)
        }
        try env.recordStorage.save(records: records)
        for id in ids {
            try env.backend.set(Data(repeating: 1, count: id == "bad" ? 3 : 20), key: "tronAddress_\(id)_data")
        }
        env.backend.keyReadErrors["tronAddress_locked_data"] = KeychainAccess.Status.interactionNotAllowed
        let loaded = try env.accountStorage.loadAccounts()
        #expect(loaded.accounts.map(\.id) == ["valid"])
        #expect(loaded.lostRecords.map(\.id) == ["bad"])
        #expect(loaded.unavailableRecords.map(\.id) == ["locked"])
        env.backend.keyReadErrors = [:]
        #expect(env.accountStorage.loadAccounts(records: loaded.unavailableRecords).accounts.map(\.id) == ["locked"])
    }

    @Test func failedCountNeverAuthorizesWipe() throws {
        try Self.withPreservedDefaults {
            UserDefaults.standard.removeObject(forKey: Self.didLaunchOnceKey)
            let env = try Env()
            let manager = KeychainManager(storage: env.keychain, userDefaultsStorage: UserDefaultsStorage()) {
                throw CocoaError(.fileReadUnknown)
            }
            manager.handleLaunch()
            #expect(manager.isClearPending)
            #expect(!manager.retryIfNeeded())
            #expect(manager.isClearPending)
            #expect(env.backend.removeAllCount == 0)
        }
    }
}
