import Foundation
import GRDB
import Testing
@testable import WalletCore

/// Freezes the JSON of the node settings in a full backup (`monero_nodes`, `zano_nodes`, `thorchain_sync_source`),
/// which other app versions and the Android app read and write. The round trips go through the app's own backup
/// provider, so they hold whichever code owns a section.
struct SettingsBackupWireFormatTests {
    private static let passphrase = "Wire-Format-Passphrase-1"
    private static let moneroPassword = "node-secret"
    private static let passwordPlaceholder = "\"__MONERO_PASSWORD__\""

    private static let settingsJson = """
    {
      "evm_sync_sources": {"selected": [], "custom": []},
      "monero_nodes": {
        "selected": [{"blockchain_type_id": "monero", "url": "https://monero.node.example:18081"}],
        "custom": [
          {"blockchain_type_id": "monero", "url": "https://monero.node.example:18081", "isTrusted": true, "login": "user", "password": \(passwordPlaceholder)},
          {"blockchain_type_id": "monero", "url": "http://10.0.0.1:18089", "isTrusted": false}
        ]
      },
      "zano_nodes": {
        "selected": [{"blockchain_type_id": "zano", "url": "https://zano.node.example:443"}],
        "custom": [{"blockchain_type_id": "zano", "url": "https://zano.node.example:443"}]
      },
      "zcash_endpoints": {"selected": [], "custom": []},
      "thorchain_sync_source": {"blockchain_type_id": "mayachain", "name": "Mayanode"},
      "btc_modes": [],
      "swap_providers": [],
      "indicators": {"ma": [], "rsi": [], "macd": []},
      "indicators_shown": true,
      "language": "en",
      "currency": "USD",
      "theme_mode": "system",
      "show_market": true,
      "price_change_mode": "hour_24",
      "launch_screen": "auto",
      "conversion_token_query_id": null,
      "balance_hide_buttons": false,
      "balance_primary_value": "coin",
      "balance_auto_hide": false,
      "app_icon": "Main"
    }
    """

    /// The same settings without the three node keys, as an older or Android backup may write them.
    private static let settingsWithoutNodesJson = """
    {
      "evm_sync_sources": {"selected": [], "custom": []},
      "zcash_endpoints": {"selected": [], "custom": []},
      "btc_modes": [],
      "swap_providers": [],
      "indicators": {"ma": [], "rsi": [], "macd": []},
      "indicators_shown": true,
      "language": "en",
      "currency": "USD",
      "theme_mode": "system",
      "show_market": true,
      "price_change_mode": "hour_24",
      "launch_screen": "auto",
      "conversion_token_query_id": null,
      "balance_hide_buttons": false,
      "balance_primary_value": "coin",
      "balance_auto_hide": false,
      "app_icon": "Main"
    }
    """

    @Test func settingsKeepTheirJsonThroughDecodeAndEncode() throws {
        let json = try Self.settingsJson(encryptedPassword: Self.encryptedMoneroPassword())

        let decoded = try JSONDecoder().decode(SettingsBackup.self, from: Data(json.utf8))
        let encoded = try JSONEncoder().encode(decoded)

        #expect(try Self.object(encoded) == Self.object(Data(json.utf8)))
    }

    @Test func fullBackupRoundTripKeepsNodesAndMoneroCredentials() throws {
        let json = try Self.settingsJson(encryptedPassword: Self.encryptedMoneroPassword())
        let settings = try roundTrip(settingsJson: json)
        var expected = try Self.object(Data(json.utf8))

        let encryptedPassword = try Self.moneroPassword(settings: settings)
        #expect(try Self.decrypt(password: encryptedPassword) == Self.moneroPassword)

        // the password is encrypted again with a fresh salt and vector, so only its plain value is comparable
        expected = try Self.replacingMoneroPassword(settings: expected)
        let actual = try Self.replacingMoneroPassword(settings: settings)

        #expect(actual == expected)
    }

    @Test func fullBackupWithoutNodeKeysWritesEmptySections() throws {
        let settings = try roundTrip(settingsJson: Self.settingsWithoutNodesJson)

        let emptyNodes: NSDictionary = ["selected": [Any](), "custom": [Any]()]
        #expect(settings["monero_nodes"] as? NSDictionary == emptyNodes)
        #expect(settings["zano_nodes"] as? NSDictionary == emptyNodes)
        #expect(settings["thorchain_sync_source"] as? NSDictionary == ["blockchain_type_id": "thorchain"])
    }

    /// The device-to-file path every real backup takes: the app's backup of the nodes on the device, encrypted into the
    /// file form. The device's custom Zano nodes and selection are replaced for the run and put back after it, so the
    /// cases run one at a time.
    @Suite(.serialized) struct DeviceToFile {
        private static let zanoKey = "zano_nodes"
        private static let zanoNodeTable = "zanoNodes"

        /// The Zano nodes seeded on the device, in the plain section form. The custom nodes are seeded in URL order,
        /// which is also the order the table returns them in.
        private static let seededZanoNodesJson = """
        {
          "selected": [{"blockchain_type_id": "zano", "url": "https://zano.node.example:443"}],
          "custom": [
            {"blockchain_type_id": "zano", "url": "http://10.0.0.2:10500"},
            {"blockchain_type_id": "zano", "url": "https://zano.node.example:443"}
          ]
        }
        """

        /// What the code before the plugin extraction wrote for the seeded nodes: the selected node, then every custom
        /// node record.
        private static let expectedZanoNodesJson = """
        {
          "selected": [{"blockchain_type_id": "zano", "url": "https://zano.node.example:443"}],
          "custom": [
            {"blockchain_type_id": "zano", "url": "http://10.0.0.2:10500"},
            {"blockchain_type_id": "zano", "url": "https://zano.node.example:443"}
          ]
        }
        """

        /// What the code before the plugin extraction wrote without the custom RPC section.
        private static let expectedEmptyZanoNodesJson = """
        {"selected": [], "custom": []}
        """

        @Test func fullBackupWritesTheDeviceZanoNodes() throws {
            let zanoNodes = try zanoNodes(sections: Set(BackupSection.allCases))

            #expect(try zanoNodes == SettingsBackupWireFormatTests.object(Data(Self.expectedZanoNodesJson.utf8)))
        }

        @Test func fullBackupWithoutCustomRpcWritesEmptyZanoNodes() throws {
            let zanoNodes = try zanoNodes(sections: Set(BackupSection.allCases).subtracting([.customRpc]))

            #expect(try zanoNodes == SettingsBackupWireFormatTests.object(Data(Self.expectedEmptyZanoNodesJson.utf8)))
        }

        /// The `zano_nodes` object of a full backup of the seeded device, with `sections`.
        private func zanoNodes(sections: Set<BackupSection>) throws -> NSDictionary {
            let capability = try #require(Core.shared.registry.settingsBackupCapabilities.first { $0.settingsBackupKey == Self.zanoKey })
            let database = try Self.database()

            let deviceNodes = try capability.settingsBackupSection(includeCustomNodes: true)
            defer {
                try? Self.deleteCustomNodes(database: database)
                capability.restoreSettingsBackupSection(deviceNodes)
            }

            try Self.deleteCustomNodes(database: database)
            capability.restoreSettingsBackupSection(Data(Self.seededZanoNodesJson.utf8))

            let provider = Core.shared.appBackupProvider
            let raw = try provider.fullBackup(accountIds: [], sections: sections)
            let fullBackup = try provider.encrypt(raw: raw, passphrase: SettingsBackupWireFormatTests.passphrase, sections: sections)
            let object = try SettingsBackupWireFormatTests.object(JSONEncoder().encode(fullBackup))
            let settings = try #require(object["settings"] as? NSDictionary)

            return try #require(settings[Self.zanoKey] as? NSDictionary)
        }

        /// The app's database: the backup section restores custom nodes but has no way to remove them.
        private static func database() throws -> DatabaseQueue {
            var configuration = Configuration()
            configuration.busyMode = .timeout(10)
            let url = Core.shared.databaseDirectoryURL.appendingPathComponent("bank.sqlite")
            return try DatabaseQueue(path: url.path, configuration: configuration)
        }

        private static func deleteCustomNodes(database: DatabaseQueue) throws {
            try database.write { db in
                try db.execute(sql: "DELETE FROM \(zanoNodeTable)")
            }
        }
    }

    /// The settings object of a full backup decoded, decrypted, encrypted again and encoded by the app.
    private func roundTrip(settingsJson: String) throws -> NSDictionary {
        let provider = Core.shared.appBackupProvider
        let fullBackup = try JSONDecoder().decode(FullBackup.self, from: Data(Self.fullBackupJson(settingsJson: settingsJson).utf8))

        let raw = try provider.decrypt(fullBackup: fullBackup, passphrase: Self.passphrase)
        let encrypted = try provider.encrypt(raw: raw, passphrase: Self.passphrase)
        let object = try Self.object(JSONEncoder().encode(encrypted))

        return try #require(object["settings"] as? NSDictionary)
    }

    private static func fullBackupJson(settingsJson: String) -> String {
        """
        {"id": "wire-format", "version": 2, "settings": \(settingsJson)}
        """
    }

    private static func encryptedMoneroPassword() throws -> String {
        let crypto = try BackupCrypto.encrypt(data: Data(moneroPassword.utf8), passphrase: passphrase)
        return try #require(String(data: JSONEncoder().encode(crypto), encoding: .utf8))
    }

    private static func settingsJson(encryptedPassword: String) -> String {
        settingsJson.replacingOccurrences(of: passwordPlaceholder, with: encryptedPassword)
    }

    private static func object(_ data: Data) throws -> NSDictionary {
        try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }

    private static func moneroPassword(settings: NSDictionary) throws -> Any {
        let moneroNodes = try #require(settings["monero_nodes"] as? NSDictionary)
        let custom = try #require(moneroNodes["custom"] as? [NSDictionary])
        return try #require(custom.first?["password"])
    }

    private static func decrypt(password: Any) throws -> String? {
        let data = try JSONSerialization.data(withJSONObject: password)
        let crypto = try JSONDecoder().decode(BackupCrypto.self, from: data)
        return try String(data: crypto.decrypt(passphrase: passphrase), encoding: .utf8)
    }

    private static func replacingMoneroPassword(settings: NSDictionary) throws -> NSDictionary {
        let result = try #require(settings.mutableCopy() as? NSMutableDictionary)
        let moneroNodes = try #require((settings["monero_nodes"] as? NSDictionary)?.mutableCopy() as? NSMutableDictionary)
        var custom = try #require(moneroNodes["custom"] as? [NSDictionary])
        let first = try #require(custom.first?.mutableCopy() as? NSMutableDictionary)
        first["password"] = "encrypted"
        custom[0] = first
        moneroNodes["custom"] = custom
        result["monero_nodes"] = moneroNodes
        return result
    }
}
