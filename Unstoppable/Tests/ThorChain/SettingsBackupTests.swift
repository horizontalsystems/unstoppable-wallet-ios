import Foundation
import Testing
@testable import WalletCore

struct SettingsBackupTests {
    private static let thorChainKey = "thorchain_sync_source"

    @Test func encodesOnlySelectedThorChainFamilyId() throws {
        let capability = try Self.capability()
        let crypto = BackupSectionCrypto(passphrase: "passphrase")

        let section = try capability.decryptSettingsBackupSection(Data(#"{"name":"second"}"#.utf8), crypto: crypto)
        let fileSection = try capability.encryptSettingsBackupSection(section, crypto: crypto)
        let data = try JSONEncoder().encode(backup(pluginSections: [Self.thorChainKey: BackupJsonValue(data: fileSection)]))
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let thorChainEndpoint = try #require(object[Self.thorChainKey] as? [String: String])

        #expect(thorChainEndpoint == ["blockchain_type_id": "thorchain", "name": "second"])
    }

    @Test func decodesBackupWithoutThorChainEndpoint() throws {
        let capability = try Self.capability()
        let crypto = BackupSectionCrypto(passphrase: "passphrase")

        let data = try JSONEncoder().encode(backup(pluginSections: [:]))
        let decoded = try JSONDecoder().decode(SettingsBackup.self, from: data)
        #expect(decoded.pluginSections[Self.thorChainKey] == nil)

        let section = try capability.decryptSettingsBackupSection(nil, crypto: crypto)
        let object = try #require(JSONSerialization.jsonObject(with: section) as? [String: String])

        #expect(object == ["blockchain_type_id": "thorchain"])
    }

    @Test func unrepresentableNumberCostsOnlyItsValue() throws {
        let value = try BackupJsonValue(data: Data(#"{"name":"x","count":2,"extra":1e400}"#.utf8))

        #expect(value == .object(["name": .string("x"), "count": .int(2), "extra": .unrepresentableNumber]))

        let object = try #require(JSONSerialization.jsonObject(with: value.data()) as? [String: Any])
        #expect(object["name"] as? String == "x")
        #expect(object["count"] as? Int == 2)
        #expect(object["extra"] is NSNull)
    }

    @Test func keepsThorChainSectionWithUnrepresentableNumber() throws {
        let json = #"{"thorchain_sync_source": {"blockchain_type_id": "mayachain", "name": "Mayanode", "extra": 1e400}}"#

        let decoded = try JSONDecoder().decode(SettingsBackup.self, from: Data(json.utf8))
        let section = try #require(decoded.pluginSections[Self.thorChainKey])
        let endpoint = try JSONDecoder().decode(EndpointSection.self, from: section.data())

        #expect(endpoint.blockchainTypeId == "mayachain")
        #expect(endpoint.name == "Mayanode")
    }

    @Test func numbersKeepTheirValuesThroughDecodeAndEncode() throws {
        let json = #"{"min":-9223372036854775808,"max":18446744073709551615,"double":1.5}"#

        let value = try BackupJsonValue(data: Data(json.utf8))

        #expect(value == .object(["min": .int(Int64.min), "max": .uint(UInt64.max), "double": .double(1.5)]))
        let encoded = try String(decoding: value.data(), as: UTF8.self)
        #expect(encoded.contains(#""min":-9223372036854775808"#))
        #expect(encoded.contains(#""max":18446744073709551615"#))
        #expect(encoded.contains(#""double":1.5"#))
    }

    private struct EndpointSection: Decodable {
        let blockchainTypeId: String
        let name: String

        enum CodingKeys: String, CodingKey {
            case blockchainTypeId = "blockchain_type_id"
            case name
        }
    }

    private static func capability() throws -> SettingsBackupCapability {
        try #require(Core.shared.registry.settingsBackupCapabilities.first { $0.settingsBackupKey == thorChainKey })
    }

    private func backup(pluginSections: [String: BackupJsonValue]) -> SettingsBackup {
        SettingsBackup(
            evmSyncSources: .init(selected: [], custom: []),
            zcashEndpoints: .init(selected: [], custom: [], autoSelect: nil),
            btcModes: [],
            remoteContactsSync: nil,
            swapProviders: [],
            chartIndicators: .init(ma: [], rsi: [], macd: []),
            indicatorsShown: true,
            currentLanguage: "en",
            baseCurrency: "USD",
            mode: .system,
            showMarketTab: true,
            priceChangeMode: .hour24,
            launchScreen: .auto,
            conversionTokenQueryId: nil,
            balanceHideButtons: false,
            balancePrimaryValue: .coin,
            balanceAutoHide: false,
            appIcon: "Main",
            pluginSections: pluginSections
        )
    }
}
