import Foundation
import GRDB
import MarketKit
import Testing
@testable import WalletCore

/// Freezes the JSON of the node settings in a full backup (`monero_nodes`, `zano_nodes`, `thorchain_sync_source`,
/// `zcash_endpoints`), which other app versions and the Android app read and write. The round trips go through the
/// app's own backup provider, so they hold whichever code owns a section.
/// The device-to-file suites below seed the test host's app database, and the Zano seed writes through the app's own
/// database pool, where a write that finds the database locked by another connection fails at once; so every test in
/// this suite and its child suites runs one at a time.
@Suite(.serialized)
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
      "zcash_endpoints": {
        "selected": [{"blockchain_type_id": "zcash", "url": "https://zcash.node.example:443"}],
        "custom": [{"blockchain_type_id": "zcash", "url": "https://zcash.node.example:443"}],
        "auto_select": false
      },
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

    /// The same settings without the four node keys, as an older or Android backup may write them.
    private static let settingsWithoutNodesJson = """
    {
      "evm_sync_sources": {"selected": [], "custom": []},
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

    @Test func evmAutoSelectKeepsItsJsonThroughDecodeAndEncode() async throws {
        let evmSyncSources = """
        {"selected": [], "custom": [], "auto_select": [{"blockchain_type_id": "ethereum", "enabled": true}, {"blockchain_type_id": "polygon", "enabled": false}]}
        """
        let json = Self.settingsWithoutNodesJson.replacingOccurrences(
            of: #""evm_sync_sources": {"selected": [], "custom": []}"#,
            with: #""evm_sync_sources": "# + evmSyncSources
        )
        let expected = try Self.object(Data(evmSyncSources.utf8))

        let decoded = try JSONDecoder().decode(SettingsBackup.self, from: Data(json.utf8))
        let encoded = try Self.object(JSONEncoder().encode(decoded))
        #expect(encoded["evm_sync_sources"] as? NSDictionary == expected)

        let settings = try await roundTrip(settingsJson: json)
        #expect(settings["evm_sync_sources"] as? NSDictionary == expected)
    }

    @Test func pluginSectionKeepsAnIntegerAboveInt64Max() throws {
        let json = #"{"future_section": {"id": 18446744073709551615}}"#

        let decoded = try JSONDecoder().decode(SettingsBackup.self, from: Data(json.utf8))
        let encoded = try JSONEncoder().encode(decoded)

        #expect(String(decoding: encoded, as: UTF8.self).contains(#""id":18446744073709551615"#))
    }

    @Test func fullBackupRoundTripKeepsNodesAndMoneroCredentials() async throws {
        let json = try Self.settingsJson(encryptedPassword: Self.encryptedMoneroPassword())
        let settings = try await roundTrip(settingsJson: json)
        var expected = try Self.object(Data(json.utf8))

        let encryptedPassword = try Self.moneroPassword(settings: settings)
        #expect(try Self.decrypt(password: encryptedPassword) == Self.moneroPassword)

        // the password is encrypted again with a fresh salt and vector, so only its plain value is comparable
        expected = try Self.replacingMoneroPassword(settings: expected)
        let actual = try Self.replacingMoneroPassword(settings: settings)

        #expect(actual == expected)
    }

    @Test func fullBackupWithoutNodeKeysWritesEmptySections() async throws {
        let settings = try await roundTrip(settingsJson: Self.settingsWithoutNodesJson)

        let emptyNodes: NSDictionary = ["selected": [Any](), "custom": [Any]()]
        #expect(settings["monero_nodes"] as? NSDictionary == emptyNodes)
        #expect(settings["zano_nodes"] as? NSDictionary == emptyNodes)
        #expect(settings["zcash_endpoints"] as? NSDictionary == emptyNodes)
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

        @Test func fullBackupWritesTheDeviceZanoNodes() async throws {
            let zanoNodes = try await zanoNodes(sections: Set(BackupSection.allCases))

            #expect(try zanoNodes == SettingsBackupWireFormatTests.object(Data(Self.expectedZanoNodesJson.utf8)))
        }

        @Test func fullBackupWithoutCustomRpcWritesEmptyZanoNodes() async throws {
            let zanoNodes = try await zanoNodes(sections: Set(BackupSection.allCases).subtracting([.customRpc]))

            #expect(try zanoNodes == SettingsBackupWireFormatTests.object(Data(Self.expectedEmptyZanoNodesJson.utf8)))
        }

        /// The `zano_nodes` object of a full backup of the seeded device, with `sections`.
        private func zanoNodes(sections: Set<BackupSection>) async throws -> NSDictionary {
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
            let seededSelection = try await database.read { db in
                try BlockchainSettingRecord.filter(ZanoNodeSeed.selectionFilter).fetchOne(db)
            }
            try #require(seededSelection?.value == seededSelectedUrl)

            let provider = Core.shared.appBackupProvider
            let raw = try provider.fullBackup(accountIds: [], sections: sections)
            let fullBackup = try await provider.encrypt(raw: raw, passphrase: SettingsBackupWireFormatTests.passphrase, sections: sections)
            let object = try SettingsBackupWireFormatTests.object(JSONEncoder().encode(fullBackup))
            let settings = try #require(object["settings"] as? NSDictionary)

            return try #require(settings[Self.zanoKey] as? NSDictionary)
        }
    }

    /// The device-to-file path of the Monero nodes: the app's backup of the nodes on the device, their passwords
    /// encrypted into the file form. A case writes custom Monero nodes and a selection straight into the app database,
    /// then deletes the seeded custom nodes and puts back a stored selection that is not a seeded node, removing the
    /// selection otherwise; so the cases run one at a time.
    /// The suite seeds fake Monero nodes, so it does not run on a host with an active Monero wallet or with custom Monero
    /// nodes other than the seeded ones.
    @Suite(.serialized, .enabled("Seeds fake Monero nodes: needs a host without an active Monero wallet or custom Monero nodes other than the seeded ones") { try MoneroNodeSeed.canSeed() })
    struct MoneroDeviceToFile {
        private static let moneroKey = "monero_nodes"

        /// What the code before the plugin extraction wrote for the seeded nodes: the selected node, then every custom
        /// node record, a password encrypted (the placeholder) and an empty one left out.
        private static let expectedMoneroNodesJson = """
        {
          "selected": [{"blockchain_type_id": "monero", "url": "https://monero.node.example:18081"}],
          "custom": [
            {"blockchain_type_id": "monero", "url": "http://192.0.2.1:18089", "isTrusted": false},
            {"blockchain_type_id": "monero", "url": "http://192.0.2.2:18089", "isTrusted": false, "login": "guest"},
            {"blockchain_type_id": "monero", "url": "https://monero.node.example:18081", "isTrusted": true, "login": "user", "password": "encrypted"}
          ]
        }
        """

        /// What the code before the plugin extraction wrote without the custom RPC section.
        private static let expectedEmptyMoneroNodesJson = """
        {"selected": [], "custom": []}
        """

        @Test func fullBackupWritesTheDeviceMoneroNodes() async throws {
            let moneroNodes = try await moneroNodes(sections: Set(BackupSection.allCases))

            let custom = try #require(moneroNodes["custom"] as? [NSDictionary])
            let password = try #require(custom.last?["password"])
            #expect(try SettingsBackupWireFormatTests.decrypt(password: password) == MoneroNodeSeed.password)

            // the password is encrypted with a fresh salt and vector, so only its plain value is comparable
            #expect(try Self.replacingLastPassword(moneroNodes: moneroNodes) == SettingsBackupWireFormatTests.object(Data(Self.expectedMoneroNodesJson.utf8)))
        }

        @Test func fullBackupWithoutCustomRpcWritesEmptyMoneroNodes() async throws {
            let moneroNodes = try await moneroNodes(sections: Set(BackupSection.allCases).subtracting([.customRpc]))

            #expect(try moneroNodes == SettingsBackupWireFormatTests.object(Data(Self.expectedEmptyMoneroNodesJson.utf8)))
        }

        /// The `monero_nodes` object of a full backup of the seeded device, with `sections`.
        private func moneroNodes(sections: Set<BackupSection>) async throws -> NSDictionary {
            let database = try MoneroNodeSeed.database()

            let storedSelection = try MoneroNodeSeed.storedSelection(database: database)

            defer {
                do {
                    try MoneroNodeSeed.cleanUp(database: database, storedSelection: storedSelection)
                } catch {
                    Issue.record(error)
                }
            }

            try MoneroNodeSeed.seed(database: database)

            let provider = Core.shared.appBackupProvider
            let raw = try provider.fullBackup(accountIds: [], sections: sections)
            let fullBackup = try await provider.encrypt(raw: raw, passphrase: SettingsBackupWireFormatTests.passphrase, sections: sections)
            let object = try SettingsBackupWireFormatTests.object(JSONEncoder().encode(fullBackup))
            let settings = try #require(object["settings"] as? NSDictionary)

            return try #require(settings[Self.moneroKey] as? NSDictionary)
        }

        private static func replacingLastPassword(moneroNodes: NSDictionary) throws -> NSDictionary {
            let result = try #require(moneroNodes.mutableCopy() as? NSMutableDictionary)
            var custom = try #require(moneroNodes["custom"] as? [NSDictionary])
            let last = try #require(custom.last?.mutableCopy() as? NSMutableDictionary)
            last["password"] = "encrypted"
            custom[custom.count - 1] = last
            result["custom"] = custom
            return result
        }
    }

    /// The device-to-file path of the THORChain endpoint: the app's backup of the endpoint family selected on the
    /// device and its Auto-Select flag. A case writes a selection and the flag straight into the app database, then puts
    /// back the stored ones, removing them when there were none; so the cases run one at a time.
    /// The suite changes the stored THORChain endpoint while it runs, so it does not run on a host with an active
    /// THORChain or Maya wallet.
    @Suite(.serialized, .enabled("Seeds a THORChain endpoint selection: needs a host without an active THORChain or Maya wallet") { try ThorChainEndpointSeed.canSeed() })
    struct ThorChainDeviceToFile {
        private static let thorChainKey = "thorchain_sync_source"

        /// The seeded selection with no stored Auto-Select flag: the code before the plugin extraction wrote the family
        /// alone; Auto-Select added the flag, which reads as off on a family other than the first.
        private static let expectedEndpointJson = """
        {"blockchain_type_id": "thorchain", "name": "Keplr", "auto_select": false}
        """

        /// The seeded selection with the Auto-Select flag stored as on.
        private static let expectedAutoSelectEndpointJson = """
        {"blockchain_type_id": "thorchain", "name": "Keplr", "auto_select": true}
        """

        /// What the code before the plugin extraction wrote without the custom RPC section.
        private static let expectedEmptyEndpointJson = """
        {"blockchain_type_id": "thorchain"}
        """

        @Test func fullBackupWritesTheDeviceThorChainEndpoint() async throws {
            let endpoint = try await thorChainEndpoint(sections: Set(BackupSection.allCases))

            #expect(try endpoint == SettingsBackupWireFormatTests.object(Data(Self.expectedEndpointJson.utf8)))
        }

        @Test func fullBackupWritesTheDeviceThorChainAutoSelect() async throws {
            let endpoint = try await thorChainEndpoint(sections: Set(BackupSection.allCases), autoSelect: true)

            #expect(try endpoint == SettingsBackupWireFormatTests.object(Data(Self.expectedAutoSelectEndpointJson.utf8)))
        }

        @Test func fullBackupWithoutCustomRpcWritesNoThorChainEndpoint() async throws {
            let endpoint = try await thorChainEndpoint(sections: Set(BackupSection.allCases).subtracting([.customRpc]))

            #expect(try endpoint == SettingsBackupWireFormatTests.object(Data(Self.expectedEmptyEndpointJson.utf8)))
        }

        /// The `thorchain_sync_source` object of a full backup of the seeded device, with `sections`, and the
        /// Auto-Select flag stored as `autoSelect`, or not stored when it is nil.
        private func thorChainEndpoint(sections: Set<BackupSection>, autoSelect: Bool? = nil) async throws -> NSDictionary {
            let database = try ThorChainEndpointSeed.database()

            let storedSettings = try ThorChainEndpointSeed.storedSettings(database: database)

            defer {
                do {
                    try ThorChainEndpointSeed.cleanUp(database: database, storedSettings: storedSettings)
                } catch {
                    Issue.record(error)
                }
            }

            try ThorChainEndpointSeed.seed(database: database, autoSelect: autoSelect)

            let provider = Core.shared.appBackupProvider
            let raw = try provider.fullBackup(accountIds: [], sections: sections)
            let fullBackup = try await provider.encrypt(raw: raw, passphrase: SettingsBackupWireFormatTests.passphrase, sections: sections)
            let object = try SettingsBackupWireFormatTests.object(JSONEncoder().encode(fullBackup))
            let settings = try #require(object["settings"] as? NSDictionary)

            return try #require(settings[Self.thorChainKey] as? NSDictionary)
        }
    }

    /// The device-to-file path of the Zcash endpoints: the app's backup of the custom nodes, the selected node and the
    /// auto-select flag on the device. A case writes custom Zcash nodes, a selection and the flag straight into the app
    /// database, then deletes the seeded custom nodes and puts back the stored selection and flag, removing them when
    /// there were none; so the cases run one at a time.
    /// The suite seeds fake Zcash nodes, so it does not run on a host with an active Zcash wallet or with custom Zcash
    /// nodes other than the seeded ones.
    @Suite(.serialized, .enabled("Seeds fake Zcash nodes: needs a host without an active Zcash wallet or custom Zcash nodes other than the seeded ones") { try ZcashNodeSeed.canSeed() })
    struct ZcashDeviceToFile {
        private static let zcashKey = "zcash_endpoints"
        private static let customNodesKey = "customZcashNodes"

        /// What the code before the plugin extraction wrote for the seeded nodes: the selected node, every custom node
        /// record and the auto-select flag.
        private static let expectedEndpointsJson = """
        {
          "selected": [{"blockchain_type_id": "zcash", "url": "https://zcash.node.example:443"}],
          "custom": [
            {"blockchain_type_id": "zcash", "url": "https://192.0.2.1:443"},
            {"blockchain_type_id": "zcash", "url": "https://zcash.node.example:443"}
          ],
          "auto_select": false
        }
        """

        /// What the code before the plugin extraction wrote without the custom RPC section.
        private static let expectedEmptyEndpointsJson = """
        {"selected": [], "custom": []}
        """

        @Test func fullBackupWritesTheDeviceZcashEndpoints() async throws {
            let endpoints = try await zcashEndpoints(sections: Set(BackupSection.allCases))

            #expect(try endpoints == SettingsBackupWireFormatTests.object(Data(Self.expectedEndpointsJson.utf8)))
        }

        @Test func fullBackupWithoutCustomRpcWritesEmptyZcashEndpoints() async throws {
            let endpoints = try await zcashEndpoints(sections: Set(BackupSection.allCases).subtracting([.customRpc]))

            #expect(try endpoints == SettingsBackupWireFormatTests.object(Data(Self.expectedEmptyEndpointsJson.utf8)))
        }

        /// The `zcash_endpoints` object of a full backup of the seeded device, with `sections`. The file form has no
        /// `customZcashNodes` key: the custom nodes are written inside `zcash_endpoints` only.
        private func zcashEndpoints(sections: Set<BackupSection>) async throws -> NSDictionary {
            let database = try ZcashNodeSeed.database()

            let stored = try ZcashNodeSeed.storedSettings(database: database)

            defer {
                do {
                    try ZcashNodeSeed.cleanUp(database: database, stored: stored)
                } catch {
                    Issue.record(error)
                }
            }

            try ZcashNodeSeed.seed(database: database)

            let provider = Core.shared.appBackupProvider
            let raw = try provider.fullBackup(accountIds: [], sections: sections)
            let fullBackup = try await provider.encrypt(raw: raw, passphrase: SettingsBackupWireFormatTests.passphrase, sections: sections)
            let object = try SettingsBackupWireFormatTests.object(JSONEncoder().encode(fullBackup))
            let settings = try #require(object["settings"] as? NSDictionary)

            #expect(settings[Self.customNodesKey] == nil)

            return try #require(settings[Self.zcashKey] as? NSDictionary)
        }
    }

    /// The settings object of a full backup decoded, decrypted, encrypted again and encoded by the app.
    private func roundTrip(settingsJson: String) async throws -> NSDictionary {
        let provider = Core.shared.appBackupProvider
        let fullBackup = try JSONDecoder().decode(FullBackup.self, from: Data(Self.fullBackupJson(settingsJson: settingsJson).utf8))

        let raw = try provider.decrypt(fullBackup: fullBackup, passphrase: Self.passphrase)
        let encrypted = try await provider.encrypt(raw: raw, passphrase: Self.passphrase)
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

/// The Monero nodes `SettingsBackupWireFormatTests.MoneroDeviceToFile` writes into the app database, and their cleanup.
/// Written straight into the tables, so the seed does not depend on the code that owns the Monero section.
private enum MoneroNodeSeed {
    private static let nodeTable = "moneroNodes"
    /// The `BlockchainSettingRecord` key the Monero node manager stores the selected node's URL under.
    private static let selectionKey = "monero-node"
    private static let selectedUrl = "https://monero.node.example:18081"

    static let password = "node-secret"

    /// The custom nodes, in URL order, which is also the order the table returns them in: `(url, isTrusted, login,
    /// password)`. The second has an empty password, which the backup leaves out.
    private static let nodes: [(url: String, isTrusted: Bool, login: String?, password: String?)] = [
        ("http://192.0.2.1:18089", false, nil, nil),
        ("http://192.0.2.2:18089", false, "guest", ""),
        (selectedUrl, true, "user", password),
    ]

    private static var seededUrls: Set<String> {
        Set(nodes.map(\.url))
    }

    /// Whether the host has no active Monero wallet and no custom Monero node besides the seeded ones, so the seed
    /// touches nothing a user relies on and the frozen JSON holds.
    /// Leftover seeded nodes from an interrupted run do not block it: the next run's cleanup removes them.
    static func canSeed() throws -> Bool {
        // a core that failed to boot fails this suite's condition with a recorded issue instead of trapping on
        // `Core.shared` while the runner plans the tests
        try #require(Core.instance != nil)

        if Core.shared.walletManager.activeWallets.contains(where: { $0.token.blockchainType == .monero }) {
            return false
        }

        return try deviceCustomUrls(database: database()).isSubset(of: seededUrls)
    }

    /// The app's database.
    static func database() throws -> DatabaseQueue {
        var configuration = Configuration()
        configuration.busyMode = .timeout(10)
        let url = Core.shared.databaseDirectoryURL.appendingPathComponent("bank.sqlite")
        return try DatabaseQueue(path: url.path, configuration: configuration)
    }

    private static var selectionFilter: SQLExpression {
        BlockchainSettingRecord.Columns.blockchainUid == BlockchainType.monero.uid && BlockchainSettingRecord.Columns.key == selectionKey
    }

    static func deviceCustomUrls(database: DatabaseQueue) throws -> Set<String> {
        try database.read { db in
            try String.fetchSet(db, Table(nodeTable).select(Column("url")))
        }
    }

    /// Writes the custom nodes and selects `selectedUrl`.
    static func seed(database: DatabaseQueue) throws {
        try database.write { db in
            for node in nodes {
                try db.execute(
                    sql: "INSERT OR REPLACE INTO \(nodeTable) (blockchainTypeUid, url, isTrusted, login, password) VALUES (?, ?, ?, ?, ?)",
                    arguments: [BlockchainType.monero.uid, node.url, node.isTrusted, node.login, node.password]
                )
            }

            try BlockchainSettingRecord.filter(selectionFilter).deleteAll(db)
            try BlockchainSettingRecord(blockchainUid: BlockchainType.monero.uid, key: selectionKey, value: selectedUrl).insert(db)
        }
    }

    /// The selection stored on the device before the seed, or nil when there is none or it is a seeded node left by an
    /// interrupted run.
    static func storedSelection(database: DatabaseQueue) throws -> BlockchainSettingRecord? {
        let selection = try database.read { db in
            try BlockchainSettingRecord.filter(selectionFilter).fetchOne(db)
        }

        return selection.flatMap { seededUrls.contains($0.value) ? nil : $0 }
    }

    /// Deletes the seeded custom nodes and puts `storedSelection` back, or removes the selection when it is nil.
    /// The seeded nodes are deleted even when they were already on the device: their hosts are reserved for
    /// documentation (`monero.node.example`, `192.0.2.x`), so in practice only a run of this suite that did not finish
    /// its cleanup leaves them there.
    static func cleanUp(database: DatabaseQueue, storedSelection: BlockchainSettingRecord?) throws {
        let seededUrls = seededUrls

        try database.write { db in
            try Table(nodeTable).filter(seededUrls.contains(Column("url"))).deleteAll(db)
            try BlockchainSettingRecord.filter(selectionFilter).deleteAll(db)

            if let storedSelection {
                try storedSelection.insert(db)
            }
        }
    }
}

/// The THORChain endpoint selection and Auto-Select flag `SettingsBackupWireFormatTests.ThorChainDeviceToFile` writes
/// into the app database, and their cleanup. Written straight into the table, so the seed does not depend on the code
/// that owns the THORChain section.
private enum ThorChainEndpointSeed {
    /// The `BlockchainSettingRecord` key the THORChain endpoint manager stores the selected family's id under.
    private static let selectionKey = "thorchain-endpoint-family"
    /// The `BlockchainSettingRecord` key the THORChain endpoint manager stores the Auto-Select flag under.
    private static let autoSelectKey = "thorchain-auto-select"
    /// A family of the THORChain endpoint configuration that is not its first, which the backup writes when nothing
    /// is stored.
    private static let selectedFamilyId = "Keplr"

    /// Whether the host has no active THORChain or Maya wallet, so the seed touches nothing a user relies on.
    static func canSeed() throws -> Bool {
        // a core that failed to boot fails this suite's condition with a recorded issue instead of trapping on
        // `Core.shared` while the runner plans the tests
        try #require(Core.instance != nil)

        return !Core.shared.walletManager.activeWallets.contains { [.thorChain, .mayaChain].contains($0.token.blockchainType) }
    }

    /// The app's database.
    static func database() throws -> DatabaseQueue {
        var configuration = Configuration()
        configuration.busyMode = .timeout(10)
        let url = Core.shared.databaseDirectoryURL.appendingPathComponent("bank.sqlite")
        return try DatabaseQueue(path: url.path, configuration: configuration)
    }

    private static var settingsFilter: SQLExpression {
        BlockchainSettingRecord.Columns.blockchainUid == BlockchainType.thorChain.uid && [selectionKey, autoSelectKey].contains(BlockchainSettingRecord.Columns.key)
    }

    /// Selects `selectedFamilyId` and stores the Auto-Select flag as `autoSelect`, or no flag when it is nil.
    static func seed(database: DatabaseQueue, autoSelect: Bool?) throws {
        try database.write { db in
            try BlockchainSettingRecord.filter(settingsFilter).deleteAll(db)
            try BlockchainSettingRecord(blockchainUid: BlockchainType.thorChain.uid, key: selectionKey, value: selectedFamilyId).insert(db)

            if let autoSelect {
                try BlockchainSettingRecord(blockchainUid: BlockchainType.thorChain.uid, key: autoSelectKey, value: autoSelect ? "true" : "false").insert(db)
            }
        }
    }

    /// The selection and the Auto-Select flag stored on the device before the seed. The seeded values are real ones,
    /// so values a run left behind when it did not finish its cleanup are kept as the device's own.
    static func storedSettings(database: DatabaseQueue) throws -> [BlockchainSettingRecord] {
        try database.read { db in
            try BlockchainSettingRecord.filter(settingsFilter).fetchAll(db)
        }
    }

    /// Puts `storedSettings` back, removing the selection and the flag where they were not stored.
    static func cleanUp(database: DatabaseQueue, storedSettings: [BlockchainSettingRecord]) throws {
        try database.write { db in
            try BlockchainSettingRecord.filter(settingsFilter).deleteAll(db)

            for record in storedSettings {
                try record.insert(db)
            }
        }
    }
}

/// The Zcash endpoints `SettingsBackupWireFormatTests.ZcashDeviceToFile` writes into the app database, and their cleanup.
/// Written straight into the tables, so the seed does not depend on the code that owns the Zcash section.
private enum ZcashNodeSeed {
    private static let nodeTable = "zcashNodes"
    /// The `BlockchainSettingRecord` key the Zcash node manager stores the selected node's URL under.
    private static let selectionKey = "zcash-node"
    /// The `BlockchainSettingRecord` key the Zcash node manager stores the auto-select flag under.
    private static let autoSelectKey = "endpoint-auto-select"
    private static let selectedUrl = "https://zcash.node.example:443"

    /// The custom nodes, in URL order, which is also the order the table returns them in.
    private static let urls = ["https://192.0.2.1:443", selectedUrl]

    private static var seededUrls: Set<String> {
        Set(urls)
    }

    /// Whether the host has no active Zcash wallet and no custom Zcash node besides the seeded ones, so the seed
    /// touches nothing a user relies on and the frozen JSON holds.
    /// Leftover seeded nodes from an interrupted run do not block it: the next run's cleanup removes them.
    static func canSeed() throws -> Bool {
        // a core that failed to boot fails this suite's condition with a recorded issue instead of trapping on
        // `Core.shared` while the runner plans the tests
        try #require(Core.instance != nil)

        if Core.shared.walletManager.activeWallets.contains(where: { $0.token.blockchainType == .zcash }) {
            return false
        }

        return try deviceCustomUrls(database: database()).isSubset(of: seededUrls)
    }

    /// The app's database.
    static func database() throws -> DatabaseQueue {
        var configuration = Configuration()
        configuration.busyMode = .timeout(10)
        let url = Core.shared.databaseDirectoryURL.appendingPathComponent("bank.sqlite")
        return try DatabaseQueue(path: url.path, configuration: configuration)
    }

    private static func filter(key: String) -> SQLExpression {
        BlockchainSettingRecord.Columns.blockchainUid == BlockchainType.zcash.uid && BlockchainSettingRecord.Columns.key == key
    }

    static func deviceCustomUrls(database: DatabaseQueue) throws -> Set<String> {
        try database.read { db in
            try String.fetchSet(db, Table(nodeTable).select(Column("url")))
        }
    }

    /// Writes the custom nodes, selects `selectedUrl` and turns auto-select off.
    static func seed(database: DatabaseQueue) throws {
        try database.write { db in
            for url in urls {
                try db.execute(
                    sql: "INSERT OR REPLACE INTO \(nodeTable) (blockchainTypeUid, url) VALUES (?, ?)",
                    arguments: [BlockchainType.zcash.uid, url]
                )
            }

            try BlockchainSettingRecord.filter(filter(key: selectionKey)).deleteAll(db)
            try BlockchainSettingRecord(blockchainUid: BlockchainType.zcash.uid, key: selectionKey, value: selectedUrl).insert(db)
            try BlockchainSettingRecord.filter(filter(key: autoSelectKey)).deleteAll(db)
            try BlockchainSettingRecord(blockchainUid: BlockchainType.zcash.uid, key: autoSelectKey, value: "false").insert(db)
        }
    }

    /// The selection and the auto-select flag stored on the device before the seed. A selection that is a seeded node
    /// left by an interrupted run reads as none; the seeded flag is a real value, so a flag a run left behind is kept
    /// as the device's own.
    static func storedSettings(database: DatabaseQueue) throws -> (selection: BlockchainSettingRecord?, autoSelect: BlockchainSettingRecord?) {
        try database.read { db in
            let selection = try BlockchainSettingRecord.filter(filter(key: selectionKey)).fetchOne(db)
            let autoSelect = try BlockchainSettingRecord.filter(filter(key: autoSelectKey)).fetchOne(db)

            return (selection.flatMap { seededUrls.contains($0.value) ? nil : $0 }, autoSelect)
        }
    }

    /// Deletes the seeded custom nodes and puts the stored selection and flag back, removing each one that was not
    /// stored. The seeded nodes are deleted even when they were already on the device: their hosts are reserved for
    /// documentation (`zcash.node.example`, `192.0.2.1`), so in practice only a run of this suite that did not finish
    /// its cleanup leaves them there.
    static func cleanUp(database: DatabaseQueue, stored: (selection: BlockchainSettingRecord?, autoSelect: BlockchainSettingRecord?)) throws {
        let seededUrls = seededUrls

        try database.write { db in
            try Table(nodeTable).filter(seededUrls.contains(Column("url"))).deleteAll(db)
            try BlockchainSettingRecord.filter(filter(key: selectionKey)).deleteAll(db)
            try BlockchainSettingRecord.filter(filter(key: autoSelectKey)).deleteAll(db)

            if let selection = stored.selection {
                try selection.insert(db)
            }

            if let autoSelect = stored.autoSelect {
                try autoSelect.insert(db)
            }
        }
    }
}
