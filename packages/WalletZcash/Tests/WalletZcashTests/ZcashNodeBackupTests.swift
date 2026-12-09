import Foundation
import Testing
@testable import WalletZcash

/// The JSON of the Zcash endpoints section of a backup (moved out of the app's `NodeAutoSelectorTests`).
struct ZcashNodeBackupTests {
    @Test func backupRoundTripKeepsAutoSelect() throws {
        let backup = ZcashNodeManager.NodeBackup(selected: [], custom: [], autoSelect: false)
        let data = try JSONEncoder().encode(backup)
        let decoded = try JSONDecoder().decode(ZcashNodeManager.NodeBackup.self, from: data)
        #expect(decoded.autoSelect == false)

        let json = String(data: data, encoding: .utf8) ?? ""
        #expect(json.contains("auto_select"))
    }

    @Test func oldBackupWithoutFlagDecodesNil() throws {
        let data = Data("{\"selected\":[],\"custom\":[]}".utf8)
        let decoded = try JSONDecoder().decode(ZcashNodeManager.NodeBackup.self, from: data)
        #expect(decoded.autoSelect == nil)
    }
}
