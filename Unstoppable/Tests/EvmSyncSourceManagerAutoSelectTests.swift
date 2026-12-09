import EvmKit
import Foundation
import GRDB
import MarketKit
import RxSwift
import Testing
@testable import WalletCore

/// deterministic mainnet regardless of the host app's dev testnet toggle in UserDefaults.standard
private final class EphemeralUserDefaultsStorage: UserDefaultsStorage {
    private var values = [String: Any]()

    override func value<T>(for key: String) -> T? {
        values[key] as? T
    }

    override func set(value: (some Any)?, for key: String) {
        values[key] = value
    }
}

private struct EvmSyncSourceTestEnvironment {
    let manager: EvmSyncSourceManager
    let testNetManager: TestNetManager
    let settingsStorage: BlockchainSettingsStorage
    let syncSourceStorage: EvmSyncSourceStorage

    init() throws {
        let dbURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("evm-sync-source-tests-\(UUID().uuidString).sqlite")
        let pool = try DatabasePool(path: dbURL.path)

        try pool.write { db in
            try db.create(table: EvmSyncSourceRecord.databaseTableName) { t in
                t.column(EvmSyncSourceRecord.Columns.blockchainTypeUid.name, .text).notNull()
                t.column(EvmSyncSourceRecord.Columns.url.name, .text).notNull()
                t.column(EvmSyncSourceRecord.Columns.auth.name, .text)

                t.primaryKey([EvmSyncSourceRecord.Columns.blockchainTypeUid.name, EvmSyncSourceRecord.Columns.url.name], onConflict: .replace)
            }
            try db.create(table: BlockchainSettingRecord.databaseTableName) { t in
                t.column(BlockchainSettingRecord.Columns.blockchainUid.name, .text).notNull()
                t.column(BlockchainSettingRecord.Columns.key.name, .text).notNull()
                t.column(BlockchainSettingRecord.Columns.value.name, .text).notNull()

                t.primaryKey([BlockchainSettingRecord.Columns.blockchainUid.name, BlockchainSettingRecord.Columns.key.name], onConflict: .replace)
            }
        }

        syncSourceStorage = EvmSyncSourceStorage(dbPool: pool)
        settingsStorage = try BlockchainSettingsStorage(storage: BlockchainSettingRecordStorage(dbPool: pool))
        testNetManager = TestNetManager(userDefaultsStorage: EphemeralUserDefaultsStorage())
        manager = EvmSyncSourceManager(
            testNetManager: testNetManager,
            blockchainSettingsStorage: settingsStorage,
            evmSyncSourceStorage: syncSourceStorage
        )
    }

    func addCustom(url: String, auth: String? = nil, blockchainType: BlockchainType = .ethereum) throws {
        try syncSourceStorage.save(record: EvmSyncSourceRecord(blockchainTypeUid: blockchainType.uid, url: url, auth: auth))
    }

    func select(url: String, blockchainType: BlockchainType = .ethereum) {
        settingsStorage.save(evmSyncSourceUrl: url, blockchainType: blockchainType)
    }
}

struct EvmSyncSourceManagerAutoSelectTests {
    private let ethereum = BlockchainType.ethereum

    // MARK: Default rule

    @Test func nothingStoredIsOn() throws {
        let env = try EvmSyncSourceTestEnvironment()

        #expect(env.manager.autoSelectEnabled(blockchainType: ethereum))
    }

    @Test func storedNonFirstSourceIsOff() throws {
        let env = try EvmSyncSourceTestEnvironment()
        let defaults = env.manager.defaultSyncSources(blockchainType: ethereum)

        env.select(url: defaults[1].rpcSource.url.absoluteString)

        #expect(!env.manager.autoSelectEnabled(blockchainType: ethereum))
    }

    @Test func storedFirstSourceIsOn() throws {
        let env = try EvmSyncSourceTestEnvironment()
        let defaults = env.manager.defaultSyncSources(blockchainType: ethereum)

        env.select(url: defaults[0].rpcSource.url.absoluteString)

        #expect(env.manager.autoSelectEnabled(blockchainType: ethereum))
    }

    @Test func explicitValueWins() throws {
        let env = try EvmSyncSourceTestEnvironment()
        let defaults = env.manager.defaultSyncSources(blockchainType: ethereum)

        env.settingsStorage.save(endpointAutoSelectEnabled: false, blockchainType: ethereum)
        #expect(!env.manager.autoSelectEnabled(blockchainType: ethereum))

        env.select(url: defaults[1].rpcSource.url.absoluteString)
        env.settingsStorage.save(endpointAutoSelectEnabled: true, blockchainType: ethereum)
        #expect(env.manager.autoSelectEnabled(blockchainType: ethereum))
    }

    // MARK: Tron

    @Test func tronIsSupportedAndOnByDefault() throws {
        let env = try EvmSyncSourceTestEnvironment()

        #expect(env.manager.autoSelectSupported(blockchainType: .tron))
        #expect(env.manager.autoSelectEnabled(blockchainType: .tron))
    }

    @Test func tronStoredPublicNodeIsOff() throws {
        let env = try EvmSyncSourceTestEnvironment()

        env.select(url: Self.tronPublicNodeUrl, blockchainType: .tron)

        #expect(!env.manager.autoSelectEnabled(blockchainType: .tron))
    }

    @Test func tronExplicitFalseWins() throws {
        let env = try EvmSyncSourceTestEnvironment()

        env.settingsStorage.save(endpointAutoSelectEnabled: false, blockchainType: .tron)

        #expect(!env.manager.autoSelectEnabled(blockchainType: .tron))
    }

    @Test func tronMainnetPoolIsPredefinedNodesThenCustomHttpNode() throws {
        let env = try EvmSyncSourceTestEnvironment()
        try env.addCustom(url: "https://tron-custom.example", blockchainType: .tron)
        try env.addCustom(url: "wss://tron-custom-ws.example", blockchainType: .tron)

        let nodes = env.manager.autoSelectNodes(blockchainType: .tron)

        #expect(nodes.map(\.url.absoluteString) == [Self.tronUnstoppableUrl, Self.tronPublicNodeUrl, "https://tron-custom.example"])
        #expect(nodes[0].headers == HsApiKey.headers)
        #expect(nodes[1].headers.isEmpty)
        #expect(nodes[2].isUserAdded)
        #expect(nodes.allSatisfy { $0.auth == nil })

        guard case let .httpPool(kitNodes) = env.manager.kitRpcSource(blockchainType: .tron) else {
            Issue.record("expected a pool")
            return
        }

        #expect(kitNodes == nodes)
    }

    @Test func tronTestnetPoolIsNileOnly() throws {
        let env = try EvmSyncSourceTestEnvironment()
        try env.addCustom(url: "https://tron-custom.example", blockchainType: .tron)
        env.testNetManager.set(testNetEnabled: true)

        let nodes = env.manager.autoSelectNodes(blockchainType: .tron)

        #expect(nodes.map(\.url.absoluteString) == ["https://nile.trongrid.io/"])
    }

    @Test func autoSelectSettingsIncludeTron() throws {
        let env = try EvmSyncSourceTestEnvironment()
        env.settingsStorage.save(endpointAutoSelectEnabled: false, blockchainType: .tron)

        let tronSettings = env.manager.autoSelectSettings.filter { $0.blockchainTypeUid == BlockchainType.tron.uid }

        #expect(tronSettings.count == 1)
        #expect(tronSettings.first?.enabled == false)
    }

    @Test func restoredTronAutoSelectIsWrittenAndRebuildsKitOnce() throws {
        let env = try EvmSyncSourceTestEnvironment()
        env.settingsStorage.save(endpointAutoSelectEnabled: true, blockchainType: .tron)
        let disposeBag = DisposeBag()
        var notified = [BlockchainType]()
        env.manager.syncSourceObservable.subscribe(onNext: { notified.append($0) }).disposed(by: disposeBag)

        env.manager.restore(
            selected: [],
            custom: [],
            autoSelect: [EvmSyncSourceManager.AutoSelect(blockchainTypeUid: BlockchainType.tron.uid, enabled: false)]
        )

        #expect(!env.manager.autoSelectEnabled(blockchainType: .tron))
        #expect(notified.filter { $0 == .tron }.count == 1)
    }

    // MARK: Pool

    @Test func poolIsPredefinedNodesThenCustomHttpNodes() throws {
        let env = try EvmSyncSourceTestEnvironment()
        try env.addCustom(url: "https://custom-one.example/rpc")
        try env.addCustom(url: "wss://custom-ws.example")

        let predefinedUrls = env.manager.defaultSyncSources(blockchainType: ethereum).flatMap { $0.rpcNodes(isUserAdded: false) }.map(\.url.absoluteString)
        let poolUrls = env.manager.autoSelectNodes(blockchainType: ethereum).map(\.url.absoluteString)

        #expect(poolUrls == predefinedUrls + ["https://custom-one.example/rpc"])
        #expect(!poolUrls.contains("wss://custom-ws.example"))
    }

    @Test func poolFlattensMultiUrlSources() throws {
        let env = try EvmSyncSourceTestEnvironment()

        let poolUrls = env.manager.autoSelectNodes(blockchainType: .polygon).map(\.url.absoluteString)

        #expect(Array(poolUrls.prefix(3)) == ["https://polygon-rpc.com", "https://polygon.drpc.org", "https://polygon.llamarpc.com"])
    }

    @Test func poolRemovesDuplicatesKeepingFirst() throws {
        let env = try EvmSyncSourceTestEnvironment()
        let predefinedUrl = env.manager.defaultSyncSources(blockchainType: ethereum)[1].rpcSource.url.absoluteString
        try env.addCustom(url: predefinedUrl, auth: "custom-secret")

        let matching = env.manager.autoSelectNodes(blockchainType: ethereum).filter { $0.url.absoluteString == predefinedUrl }

        #expect(matching.count == 1)
        #expect(matching.first?.auth == nil)
    }

    @Test func poolDropsCustomNodeDifferingFromPredefinedOnlyInTrailingSlash() throws {
        let env = try EvmSyncSourceTestEnvironment()
        let predefinedUrl = env.manager.defaultSyncSources(blockchainType: ethereum)[1].rpcSource.url.absoluteString
        let otherSpelling = predefinedUrl.hasSuffix("/") ? String(predefinedUrl.dropLast()) : predefinedUrl + "/"
        try env.addCustom(url: otherSpelling, auth: "custom-secret")

        let nodes = env.manager.autoSelectNodes(blockchainType: ethereum)
        let predefinedCount = env.manager.defaultSyncSources(blockchainType: ethereum).flatMap { $0.rpcNodes(isUserAdded: false) }.count

        #expect(nodes.count == predefinedCount)
        #expect(!nodes.contains { $0.url.absoluteString == otherSpelling })
        #expect(nodes.first { $0.url.absoluteString == predefinedUrl }?.auth == nil)
    }

    @Test func poolMarksCustomNodesAsUserAdded() throws {
        let env = try EvmSyncSourceTestEnvironment()
        try env.addCustom(url: "https://custom-one.example/rpc")

        let predefinedUrls = Set(env.manager.defaultSyncSources(blockchainType: ethereum).flatMap { $0.rpcNodes(isUserAdded: false) }.map(\.url))
        let nodes = env.manager.autoSelectNodes(blockchainType: ethereum)

        let customNode = try #require(nodes.first { $0.url.absoluteString == "https://custom-one.example/rpc" })
        #expect(customNode.isUserAdded)

        let predefinedNodes = nodes.filter { predefinedUrls.contains($0.url) }
        #expect(predefinedNodes.count == predefinedUrls.count)
        #expect(predefinedNodes.allSatisfy { !$0.isUserAdded })
    }

    @Test func credentialsStayOnTheirOwnNodes() throws {
        let env = try EvmSyncSourceTestEnvironment()
        try env.addCustom(url: "https://custom-one.example/rpc", auth: "custom-secret")

        let defaults = env.manager.defaultSyncSources(blockchainType: ethereum)
        let nodes = env.manager.autoSelectNodes(blockchainType: ethereum)

        // every predefined node carries exactly the headers its own source declares, and no auth
        for source in defaults {
            guard let sourceNodes = source.rpcSource.nodes else {
                Issue.record("predefined source is not http")
                continue
            }

            for sourceNode in sourceNodes {
                let node = try #require(nodes.first { $0.url == sourceNode.url })
                #expect(node.auth == sourceNode.auth)
                #expect(node.headers == sourceNode.headers)
            }
        }

        let customNode = try #require(nodes.first { $0.url.absoluteString == "https://custom-one.example/rpc" })
        #expect(customNode.auth == "custom-secret")
        #expect(customNode.headers.isEmpty)

        #expect(nodes.filter { $0.auth != nil }.count == 1)

        let keyedNodes = nodes.filter { $0.headers[HsApiKey.headerName] != nil }
        let keyedSourceUrls = defaults.filter { !(Self.headers(of: $0).isEmpty) }.flatMap { $0.rpcNodes(isUserAdded: false) }.map(\.url)
        #expect(keyedNodes.map(\.url) == keyedSourceUrls)
    }

    @Test func poolHasNoCustomNodesOnTestnet() throws {
        let env = try EvmSyncSourceTestEnvironment()
        try env.addCustom(url: "https://custom-one.example/rpc")
        env.testNetManager.set(testNetEnabled: true)

        let predefinedUrls = env.manager.defaultSyncSources(blockchainType: ethereum).flatMap { $0.rpcNodes(isUserAdded: false) }.map(\.url.absoluteString)
        let poolUrls = env.manager.autoSelectNodes(blockchainType: ethereum).map(\.url.absoluteString)

        #expect(poolUrls == predefinedUrls)
        #expect(env.manager.allSyncSources(blockchainType: ethereum).contains { $0.rpcSource.url.absoluteString == "https://custom-one.example/rpc" })
    }

    // MARK: Restore

    @Test func restoredCustomSourceRebuildsAutoSelectKitOnce() throws {
        let env = try EvmSyncSourceTestEnvironment()
        let firstUrl = env.manager.defaultSyncSources(blockchainType: ethereum)[0].rpcSource.url.absoluteString
        let disposeBag = DisposeBag()
        var notified = [BlockchainType]()
        env.manager.syncSourceObservable.subscribe(onNext: { notified.append($0) }).disposed(by: disposeBag)

        env.manager.restore(
            selected: [EvmSyncSourceManager.SelectedSource(blockchainTypeUid: ethereum.uid, url: firstUrl)],
            custom: [
                EvmSyncSourceRecord(blockchainTypeUid: ethereum.uid, url: "https://custom-one.example/rpc", auth: nil),
                EvmSyncSourceRecord(blockchainTypeUid: BlockchainType.polygon.uid, url: "https://custom-two.example/rpc", auth: nil),
            ],
            autoSelect: [EvmSyncSourceManager.AutoSelect(blockchainTypeUid: ethereum.uid, enabled: true)]
        )

        #expect(notified.filter { $0 == ethereum }.count == 1)
        #expect(notified.filter { $0 == .polygon }.count == 1)
    }

    // MARK: Kit and HTTP sources

    @Test func kitRpcSourceIsPoolInAutoMode() throws {
        let env = try EvmSyncSourceTestEnvironment()

        guard case let .httpPool(nodes) = env.manager.kitRpcSource(blockchainType: ethereum) else {
            Issue.record("expected a pool")
            return
        }

        #expect(nodes == env.manager.autoSelectNodes(blockchainType: ethereum))

        guard case .httpPool = env.manager.httpRpcSource(blockchainType: ethereum) else {
            Issue.record("expected a pool")
            return
        }
    }

    @Test func kitRpcSourceIsSelectedSourceInManualMode() throws {
        let env = try EvmSyncSourceTestEnvironment()
        let selected = env.manager.defaultSyncSources(blockchainType: ethereum)[1]
        env.select(url: selected.rpcSource.url.absoluteString)

        guard let nodes = env.manager.kitRpcSource(blockchainType: ethereum).nodes else {
            Issue.record("expected an http source")
            return
        }

        #expect(nodes.map(\.url) == [selected.rpcSource.url])

        guard let httpNodes = env.manager.httpRpcSource(blockchainType: ethereum)?.nodes else {
            Issue.record("expected an http source")
            return
        }

        #expect(httpNodes.map(\.url) == [selected.rpcSource.url])
    }

    @Test func httpSyncSourceIsSelectedSourceNotPoolInBothModes() throws {
        let env = try EvmSyncSourceTestEnvironment()
        let selected = env.manager.defaultSyncSources(blockchainType: ethereum)[1]
        let selectedUrls = try #require(selected.rpcSource.nodes).map(\.url)
        env.select(url: selected.rpcSource.url.absoluteString)
        #expect(env.manager.autoSelectNodes(blockchainType: ethereum).count > selectedUrls.count)

        env.settingsStorage.save(endpointAutoSelectEnabled: true, blockchainType: ethereum)
        #expect(env.manager.httpSyncSource(blockchainType: ethereum)?.rpcSource.nodes?.map(\.url) == selectedUrls)

        env.settingsStorage.save(endpointAutoSelectEnabled: false, blockchainType: ethereum)
        #expect(env.manager.httpSyncSource(blockchainType: ethereum)?.rpcSource.nodes?.map(\.url) == selectedUrls)
    }

    // MARK: Helpers

    private static let tronUnstoppableUrl = "https://tron-rpc.unstoppable.money"
    private static let tronPublicNodeUrl = "https://tron-rpc.publicnode.com"

    private static func headers(of source: EvmSyncSource) -> [String: String] {
        source.rpcSource.nodes?.first?.headers ?? [:]
    }
}
