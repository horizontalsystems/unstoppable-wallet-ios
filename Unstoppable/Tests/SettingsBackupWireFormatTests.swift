import Foundation
import GRDB
import MarketKit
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

    @Test func pluginSectionKeepsAnIntegerAboveInt64Max() throws {
        let json = #"{"future_section": {"id": 18446744073709551615}}"#

        let decoded = try JSONDecoder().decode(SettingsBackup.self, from: Data(json.utf8))
        let encoded = try JSONEncoder().encode(decoded)

        #expect(String(decoding: encoded, as: UTF8.self).contains(#""id":18446744073709551615"#))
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
    /// file form. A case seeds custom Zano nodes and a selection on the device, then deletes the seeded custom nodes and
    /// puts back a stored selection that is not a seeded node, removing the selection otherwise; so the cases run one
    /// at a time.
    /// The suite seeds fake Zano nodes, so it does not run on a host with an active Zano wallet or with custom Zano nodes
    /// other than the seeded ones.
    @Suite(.serialized, .enabled("Seeds fake Zano nodes: needs a host without an active Zano wallet or custom Zano nodes other than the seeded ones") { try ZanoNodeSeed.canSeed() })
    struct DeviceToFile {
        private static let zanoKey = "zano_nodes"

        /// What the code before the plugin extraction wrote for the seeded nodes: the selected node, then every custom
        /// node record.
        private static let expectedZanoNodesJson = """
        {
          "selected": [{"blockchain_type_id": "zano", "url": "https://zano.node.example:443"}],
          "custom": [
            {"blockchain_type_id": "zano", "url": "http://192.0.2.1:10500"},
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
            let database = try ZanoNodeSeed.database()

            let storedSelection = try ZanoNodeSeed.storedSelection(database: database)

            defer {
                do {
                    try ZanoNodeSeed.cleanUp(database: database, storedSelection: storedSelection)
                } catch {
                    Issue.record(error)
                }
            }

            capability.restoreSettingsBackupSection(Data(ZanoNodeSeed.json.utf8))

            // `ZanoNodeSeed.selectionKey` is a copy of `ZanoNodeManager.nodeKey`: fails here if the two drift apart
            // or the seed did not select its node
            let seededSelectedUrl = try ZanoNodeSeed.seededSelectedUrl()
            let seededSelection = try database.read { db in
                try BlockchainSettingRecord.filter(ZanoNodeSeed.selectionFilter).fetchOne(db)
            }
            try #require(seededSelection?.value == seededSelectedUrl)

            let provider = Core.shared.appBackupProvider
            let raw = try provider.fullBackup(accountIds: [], sections: sections)
            let fullBackup = try provider.encrypt(raw: raw, passphrase: SettingsBackupWireFormatTests.passphrase, sections: sections)
            let object = try SettingsBackupWireFormatTests.object(JSONEncoder().encode(fullBackup))
            let settings = try #require(object["settings"] as? NSDictionary)

            return try #require(settings[Self.zanoKey] as? NSDictionary)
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

/// The Zano nodes `SettingsBackupWireFormatTests.DeviceToFile` seeds on the device, and their cleanup. Outside the suite
/// so that its enabling trait can read it.
private enum ZanoNodeSeed {
    private static let nodeTable = "zanoNodes"
    /// The `BlockchainSettingRecord` key `ZanoNodeManager` stores the selected node's URL under.
    private static let selectionKey = "zano-node"

    /// The Zano nodes seeded on the device, in the plain section form. The custom nodes are seeded in URL order,
    /// which is also the order the table returns them in.
    static let json = """
    {
      "selected": [{"blockchain_type_id": "zano", "url": "https://zano.node.example:443"}],
      "custom": [
        {"blockchain_type_id": "zano", "url": "http://192.0.2.1:10500"},
        {"blockchain_type_id": "zano", "url": "https://zano.node.example:443"}
      ]
    }
    """

    /// Whether the host has no active Zano wallet and no custom Zano node besides the seeded ones, so the seed
    /// touches nothing a user relies on and the frozen JSON holds.
    /// Leftover seeded nodes from an interrupted run do not block it: the next run's cleanup removes them.
    static func canSeed() throws -> Bool {
        // a core that failed to boot fails this suite's condition with a recorded issue instead of trapping on
        // `Core.shared` while the runner plans the tests
        try #require(Core.instance != nil)

        if Core.shared.walletManager.activeWallets.contains(where: { $0.token.blockchainType == .zano }) {
            return false
        }

        return try deviceCustomUrls(database: database()).isSubset(of: seededCustomUrls())
    }

    /// The app's database: the backup section restores custom nodes but has no way to remove them.
    static func database() throws -> DatabaseQueue {
        var configuration = Configuration()
        configuration.busyMode = .timeout(10)
        let url = Core.shared.databaseDirectoryURL.appendingPathComponent("bank.sqlite")
        return try DatabaseQueue(path: url.path, configuration: configuration)
    }

    static var selectionFilter: SQLExpression {
        BlockchainSettingRecord.Columns.blockchainUid == BlockchainType.zano.uid && BlockchainSettingRecord.Columns.key == selectionKey
    }

    /// The URLs of the custom nodes in `json`.
    static func seededCustomUrls() throws -> Set<String> {
        let custom = try seeded()["custom"] as? [NSDictionary] ?? []
        return Set(custom.compactMap { $0["url"] as? String })
    }

    /// The URL of the selected node in `json`.
    static func seededSelectedUrl() throws -> String {
        let selected = try #require(seeded()["selected"] as? [NSDictionary])
        return try #require(selected.first?["url"] as? String)
    }

    static func deviceCustomUrls(database: DatabaseQueue) throws -> Set<String> {
        try database.read { db in
            try String.fetchSet(db, Table(nodeTable).select(Column("url")))
        }
    }

    /// The selection stored on the device before the seed, or nil when there is none or it is a seeded node left by an
    /// interrupted run.
    static func storedSelection(database: DatabaseQueue) throws -> BlockchainSettingRecord? {
        let seededUrls = try seededCustomUrls().union([seededSelectedUrl()])
        let selection = try database.read { db in
            try BlockchainSettingRecord.filter(selectionFilter).fetchOne(db)
        }

        return selection.flatMap { seededUrls.contains($0.value) ? nil : $0 }
    }

    /// Deletes the seeded custom nodes and puts `storedSelection` back, or removes the selection when it is nil.
    /// The seeded nodes are deleted even when they were already on the device: their hosts are reserved for
    /// documentation (`zano.node.example`, `192.0.2.1`), so in practice only a run of this suite that did not finish its
    /// cleanup leaves them there.
    static func cleanUp(database: DatabaseQueue, storedSelection: BlockchainSettingRecord?) throws {
        let seededCustomUrls = try Self.seededCustomUrls()

        try database.write { db in
            try Table(nodeTable).filter(seededCustomUrls.contains(Column("url"))).deleteAll(db)

            if let storedSelection {
                try storedSelection.insert(db)
            } else {
                try BlockchainSettingRecord.filter(selectionFilter).deleteAll(db)
            }
        }
    }

    private static func seeded() throws -> NSDictionary {
        try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? NSDictionary)
    }
}
