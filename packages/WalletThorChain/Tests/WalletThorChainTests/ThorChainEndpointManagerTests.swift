import Combine
import Foundation
import GRDB
import MarketKit
import Testing
import ThorChainKit
@testable import WalletCore
@testable import WalletThorChain

struct ThorChainEndpointManagerTests {
    @Test func selectedFamilyPersistsAndBuildsSingleFamilyConfiguration() throws {
        let environment = try EndpointTestEnvironment()
        let families = try environment.manager.endpointFamilies()

        #expect(try environment.manager.endpointFamily().id == "first")

        try environment.manager.setCurrent(endpointFamily: families[1])

        let reloaded = environment.reloaded()
        #expect(try reloaded.endpointFamily().id == "second")
        #expect(try reloaded.endpointConfiguration().value.families.map(\.id) == ["second"])
    }

    @Test func selectedFamilyKeepsConfiguredMidgardURLs() throws {
        let environment = try EndpointTestEnvironment()

        let configuration = try environment.manager.endpointConfiguration()

        #expect(try configuration.value.midgardURLs == [#require(URL(string: "https://midgard.example/api/"))])
    }

    @Test func backupRestoresSelectedFamily() throws {
        let source = try EndpointTestEnvironment()
        try source.manager.setCurrent(endpointFamily: source.manager.endpointFamilies()[1])

        let restored = try EndpointTestEnvironment()
        restored.manager.restore(backup: source.manager.backup)

        #expect(try restored.manager.endpointFamily().id == "second")
    }

    @Test func restoreIgnoresUnknownFamily() throws {
        let environment = try EndpointTestEnvironment()

        environment.manager.restore(backup: .init(familyId: "unknown"))

        #expect(try environment.manager.endpointFamily().id == "first")
    }

    @Test func nothingStoredIsAutoSelect() throws {
        let environment = try EndpointTestEnvironment()

        #expect(environment.manager.autoSelectSupported)
        #expect(environment.manager.autoSelectEnabled)
    }

    @Test func storedNonFirstFamilyIsManual() throws {
        let environment = try EndpointTestEnvironment()
        environment.store(value: "second", key: ThorChainEndpointManager.endpointFamilyKey)

        #expect(!environment.reloaded().autoSelectEnabled)
    }

    @Test func storedFirstFamilyIsAutoSelect() throws {
        let environment = try EndpointTestEnvironment()
        environment.store(value: "first", key: ThorChainEndpointManager.endpointFamilyKey)

        #expect(environment.reloaded().autoSelectEnabled)
    }

    @Test func explicitFlagWinsOverDefault() throws {
        let onFirst = try EndpointTestEnvironment()
        onFirst.store(value: "first", key: ThorChainEndpointManager.endpointFamilyKey)
        onFirst.store(value: "false", key: ThorChainEndpointManager.autoSelectKey)
        #expect(!onFirst.reloaded().autoSelectEnabled)

        let onSecond = try EndpointTestEnvironment()
        onSecond.store(value: "second", key: ThorChainEndpointManager.endpointFamilyKey)
        onSecond.store(value: "true", key: ThorChainEndpointManager.autoSelectKey)
        #expect(onSecond.reloaded().autoSelectEnabled)
    }

    @Test func singleFamilyNetworkDoesNotSupportAutoSelect() throws {
        let environment = try EndpointTestEnvironment(familyCount: 1)
        environment.store(value: "true", key: ThorChainEndpointManager.autoSelectKey)
        let manager = environment.reloaded()

        #expect(!manager.autoSelectSupported)
        #expect(!manager.autoSelectEnabled)

        let configuration = try manager.endpointConfiguration()
        #expect(configuration.value.families.map(\.id) == ["first"])
        #expect(!configuration.value.policy.crossFamilyFailover)
    }

    @Test func autoSelectConfigurationHasAllFamiliesInProviderOrderWithFailoverPolicy() throws {
        let environment = try EndpointTestEnvironment()

        let configuration = try environment.manager.endpointConfiguration()

        #expect(configuration.value.families.map(\.id) == ["first", "second"])
        #expect(configuration.value.policy.crossFamilyFailover)
        #expect(configuration.value.policy.probeTimeout == ThorChainEndpointManager.autoSelectProbeTimeout)
        #expect(try configuration.value.midgardURLs == [#require(URL(string: "https://midgard.example/api/"))])
        #expect(configuration.approvedMainnetHosts == StaticThorChainEndpointProvider.approvedHosts)
    }

    @Test func manualConfigurationHasSelectedFamilyAndDefaultPolicy() throws {
        let environment = try EndpointTestEnvironment()
        try environment.manager.saveSelection(autoSelectEnabled: false, endpointFamily: environment.manager.endpointFamilies()[1])

        let configuration = try environment.manager.endpointConfiguration()

        #expect(configuration.value.families.map(\.id) == ["second"])
        #expect(configuration.value.policy == .default)
    }

    @Test func settingCurrentFamilyTurnsAutoSelectOff() throws {
        let environment = try EndpointTestEnvironment()
        environment.store(value: "true", key: ThorChainEndpointManager.autoSelectKey)
        let notifications = NotificationCounter(manager: environment.manager)

        try environment.manager.setCurrent(endpointFamily: environment.manager.endpointFamilies()[0])
        #expect(notifications.count == 1)

        let reloaded = environment.reloaded()
        #expect(!reloaded.autoSelectEnabled)
        #expect(try reloaded.endpointConfiguration().value.families.map(\.id) == ["first"])
    }

    @Test func saveSelectionPersistsFlagAndFamilyAndNotifiesOnce() throws {
        let environment = try EndpointTestEnvironment()
        let notifications = NotificationCounter(manager: environment.manager)

        try environment.manager.saveSelection(autoSelectEnabled: false, endpointFamily: environment.manager.endpointFamilies()[0])
        #expect(notifications.count == 1)

        var reloaded = environment.reloaded()
        #expect(!reloaded.autoSelectEnabled)
        #expect(try reloaded.endpointFamily().id == "first")

        try environment.manager.saveSelection(autoSelectEnabled: true, endpointFamily: environment.manager.endpointFamilies()[1])
        #expect(notifications.count == 2)

        reloaded = environment.reloaded()
        #expect(reloaded.autoSelectEnabled)
        #expect(try reloaded.endpointFamily().id == "second")
    }

    @Test func backupRoundTripsAutoSelect() throws {
        let source = try EndpointTestEnvironment()
        try source.manager.saveSelection(autoSelectEnabled: true, endpointFamily: source.manager.endpointFamilies()[1])
        let data = try JSONEncoder().encode(source.manager.backup)
        let backup = try JSONDecoder().decode(ThorChainEndpointManager.EndpointBackup.self, from: data)

        let restored = try EndpointTestEnvironment()
        restored.store(value: "false", key: ThorChainEndpointManager.autoSelectKey)
        let notifications = NotificationCounter(manager: restored.manager)
        restored.manager.restore(backup: backup)

        #expect(notifications.count == 1)
        let reloaded = restored.reloaded()
        #expect(reloaded.autoSelectEnabled)
        #expect(try reloaded.endpointFamily().id == "second")
    }

    @Test func backupWithoutAutoSelectKeepsDeviceFlag() throws {
        let environment = try EndpointTestEnvironment()
        environment.store(value: "true", key: ThorChainEndpointManager.autoSelectKey)

        environment.manager.restore(backup: .init(familyId: "second"))

        let reloaded = environment.reloaded()
        #expect(try reloaded.endpointFamily().id == "second")
        #expect(reloaded.autoSelectEnabled)
    }

    @Test func malformedAutoSelectInBackupIsIgnored() throws {
        let data = Data(#"{"blockchain_type_id":"thorchain","name":"second","auto_select":"yes"}"#.utf8)

        let backup = try JSONDecoder().decode(ThorChainEndpointManager.EndpointBackup.self, from: data)

        #expect(backup.familyId == "second")
        #expect(backup.autoSelect == nil)
    }

    @Test func backupEncodesAutoSelectKey() throws {
        let data = try JSONEncoder().encode(ThorChainEndpointManager.EndpointBackup(familyId: "first", autoSelect: false))
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(Set(object.keys) == ["blockchain_type_id", "name", "auto_select"])
        #expect(object["name"] as? String == "first")
        #expect(object["auto_select"] as? Bool == false)
    }
}

/// Counts endpoint change notifications through the public facade.
private final class NotificationCounter {
    private(set) var count = 0
    private var cancellable: AnyCancellable?

    init(manager: ThorChainEndpointManager) {
        cancellable = ThorChainEndpointSelection(blockchainType: .thorChain, endpointManager: manager)
            .changedPublisher
            .sink { [weak self] in self?.count += 1 }
    }
}

private struct EndpointTestEnvironment {
    let manager: ThorChainEndpointManager
    private let settingsStorage: BlockchainSettingsStorage
    private let endpointProvider: StaticThorChainEndpointProvider

    /// A second manager over the same storage: reading back through the one that wrote
    /// proves nothing about what was persisted.
    func reloaded() -> ThorChainEndpointManager {
        ThorChainEndpointManager(
            blockchainSettingsStorage: settingsStorage,
            endpointProvider: endpointProvider
        )
    }

    /// Writes a raw setting, as an earlier app version or another manager would have.
    func store(value: String, key: String) {
        settingsStorage.save(value: value, blockchainType: .thorChain, key: key)
    }

    init(familyCount: Int = 2) throws {
        let databaseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("thorchain-endpoint-tests-\(UUID().uuidString).sqlite")
        let dbPool = try DatabasePool(path: databaseURL.path)

        try dbPool.write { db in
            try db.create(table: BlockchainSettingRecord.databaseTableName) { table in
                table.column(BlockchainSettingRecord.Columns.blockchainUid.name, .text).notNull()
                table.column(BlockchainSettingRecord.Columns.key.name, .text).notNull()
                table.column(BlockchainSettingRecord.Columns.value.name, .text).notNull()
                table.primaryKey([BlockchainSettingRecord.Columns.blockchainUid.name, BlockchainSettingRecord.Columns.key.name], onConflict: .replace)
            }
        }

        let recordStorage = try BlockchainSettingRecordStorage(dbPool: dbPool)
        settingsStorage = BlockchainSettingsStorage(storage: recordStorage)
        endpointProvider = StaticThorChainEndpointProvider(familyCount: familyCount)
        manager = ThorChainEndpointManager(
            blockchainSettingsStorage: settingsStorage,
            endpointProvider: endpointProvider
        )
    }
}

private struct StaticThorChainEndpointProvider: IThorChainEndpointConfigurationProvider {
    static let approvedHosts: Set<String> = ["first-rest.example", "first-rpc.example", "second-rest.example", "second-rpc.example", "midgard.example"]

    var familyCount = 2

    func configuration() throws -> ThorChainEndpointConfiguration {
        let first = try ThorChainKit.EndpointFamilyDescriptor(
            id: "first",
            cosmosRestURL: URL(string: "https://first-rest.example")!,
            cometBftURL: URL(string: "https://first-rpc.example")!
        )
        let second = try ThorChainKit.EndpointFamilyDescriptor(
            id: "second",
            cosmosRestURL: URL(string: "https://second-rest.example")!,
            cometBftURL: URL(string: "https://second-rpc.example")!
        )

        return try ThorChainEndpointConfiguration(
            value: ThorChainKit.EndpointConfiguration(
                families: Array([first, second].prefix(familyCount)),
                midgardURLs: [URL(string: "https://midgard.example/api/")!]
            ),
            approvedMainnetHosts: Self.approvedHosts
        )
    }
}
