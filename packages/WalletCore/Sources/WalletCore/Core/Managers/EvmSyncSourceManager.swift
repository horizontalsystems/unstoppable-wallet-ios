import EvmKit
import Foundation
import MarketKit
import RxRelay
import RxSwift

public class EvmSyncSourceManager {
    /// The chains that have sync sources: the EVM chains and Tron.
    private static let syncSourceBlockchainTypes = EvmBlockchainManager.blockchainTypes + [BlockchainType.tron]
    private static let autoSelectBlockchainTypes = syncSourceBlockchainTypes

    private let testNetManager: TestNetManager
    private let blockchainSettingsStorage: BlockchainSettingsStorage
    private let evmSyncSourceStorage: EvmSyncSourceStorage
    private let hsApiKeyHeaders: [String: String]

    private let syncSourceRelay = PublishRelay<BlockchainType>()
    private let syncSourcesUpdatedRelay = PublishRelay<BlockchainType>()

    public init(testNetManager: TestNetManager, blockchainSettingsStorage: BlockchainSettingsStorage, evmSyncSourceStorage: EvmSyncSourceStorage) {
        self.testNetManager = testNetManager
        self.blockchainSettingsStorage = blockchainSettingsStorage
        self.evmSyncSourceStorage = evmSyncSourceStorage
        hsApiKeyHeaders = HsApiKey.headers
    }

    private func defaultTransactionSource(blockchainType: BlockchainType) -> EvmKit.TransactionSource {
        switch blockchainType {
        case .ethereum: return testNetManager.testNetEnabled ? .sepoliaEtherscan(apiKeys: AppConfig.etherscanKeys) : .ethereumEtherscan(apiKeys: AppConfig.etherscanKeys)
        case .binanceSmartChain: return .bscscan(apiKeys: AppConfig.bscscanKeys)
        case .polygon: return .polygonscan(apiKeys: AppConfig.polygonscanKeys)
        case .avalanche: return .snowtrace(apiKeys: AppConfig.snowtraceKeys)
        case .optimism: return .optimisticEtherscan(apiKeys: AppConfig.optimismEtherscanKeys)
        case .arbitrumOne: return .arbiscan(apiKeys: AppConfig.arbiscanKeys)
        case .gnosis: return .gnosis(apiKeys: AppConfig.gnosisscanKeys)
        case .fantom: return .fantom(apiKeys: AppConfig.ftmscanKeys)
        case .base: return .basescan(apiKeys: AppConfig.basescanKeys)
        // Etherscan V2 dropped zkSync Era and its own explorer was shut down, so it is read from
        // Blockscout PRO like Robinhood, with the same key
        case .zkSync: return EvmKit.TransactionSource(
                name: "zksync.blockscout.com",
                type: .etherscan(apiBaseUrl: "https://api.blockscout.com/v2", txBaseUrl: "https://zksync.blockscout.com", apiKeys: AppConfig.robinhoodKeys)
            )
        case .robinhood: return .robinhood(apiKeys: AppConfig.robinhoodKeys)
        // Arc is indexed through the shared Etherscan V2 endpoint, so it uses the Etherscan keys
        case .arc: return .arc(apiKeys: AppConfig.etherscanKeys)
        case .tron: return EvmKit.TransactionSource(name: "trongrid", type: .etherscan(apiBaseUrl: "", txBaseUrl: "", apiKeys: []))
        default: fatalError("Non-supported EVM blockchain")
        }
    }
}

extension EvmSyncSourceManager {
    var syncSourceObservable: Observable<BlockchainType> {
        syncSourceRelay.asObservable()
    }

    var syncSourcesUpdatedObservable: Observable<BlockchainType> {
        syncSourcesUpdatedRelay.asObservable()
    }

    func defaultSyncSources(blockchainType: BlockchainType) -> [EvmSyncSource] {
        switch blockchainType {
        case .ethereum:
            if testNetManager.testNetEnabled {
                return [
                    EvmSyncSource(
                        name: "Public node",
                        rpcSource: .pool(urls: [URL(string: "https://ethereum-sepolia-rpc.publicnode.com")!]),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                    EvmSyncSource(
                        name: "BlocksDecoded Sepolia",
                        rpcSource: .pool(urls: [URL(string: "\(AppConfig.marketApiUrl)/v1/ethereum-rpc/sepolia")!], headers: hsApiKeyHeaders),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                ]
            } else {
                return [
                    EvmSyncSource(
                        name: "Unstoppable",
                        rpcSource: .pool(urls: [URL(string: "https://ethereum-rpc.unstoppable.money")!], headers: hsApiKeyHeaders),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                    EvmSyncSource(
                        name: "LlamaNodes",
                        rpcSource: .pool(urls: [URL(string: "https://eth.llamarpc.com")!]),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                ]
            }
        case .binanceSmartChain:
            if testNetManager.testNetEnabled {
                return [
                    EvmSyncSource(
                        name: "Binance TestNet",
                        rpcSource: .pool(urls: [URL(string: "https://data-seed-prebsc-1-s1.binance.org:8545")!]),
                        transactionSource: EvmKit.TransactionSource(
                            name: "testnet.bscscan.com",
                            type: .etherscan(apiBaseUrl: "https://api-testnet.bscscan.com", txBaseUrl: "https://testnet.bscscan.com", apiKeys: AppConfig.bscscanKeys)
                        )
                    ),
                ]
            } else {
                return [
                    EvmSyncSource(
                        name: "Binance",
                        rpcSource: .binanceSmartChainHttp(),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                    EvmSyncSource(
                        name: "BlockRazor",
                        rpcSource: .pool(urls: [URL(string: "https://unstoppable.bsc.blockrazor.xyz")!]),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                    EvmSyncSource(
                        name: "48club",
                        rpcSource: .pool(urls: [URL(string: "https://unstoppable.rpc.48.club")!]),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                    EvmSyncSource(
                        name: "BSC RPC",
                        rpcSource: .bscRpcHttp(),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                    EvmSyncSource(
                        name: "Omnia",
                        rpcSource: .pool(urls: [URL(string: "https://endpoints.omniatech.io/v1/bsc/mainnet/public")!]),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                ]
            }
        case .polygon:
            return [
                EvmSyncSource(
                    name: "Polygon RPC",
                    rpcSource: .polygonRpcHttp(),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "LlamaNodes",
                    rpcSource: .pool(urls: [URL(string: "https://polygon.llamarpc.com")!]),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
            ]
        case .avalanche:
            return [
                EvmSyncSource(
                    name: "Avax Network",
                    rpcSource: .avaxNetworkHttp(),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "PublicNode",
                    rpcSource: .pool(urls: [URL(string: "https://avalanche-evm.publicnode.com")!]),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
            ]
        case .optimism:
            return [
                EvmSyncSource(
                    name: "Unstoppable",
                    rpcSource: .pool(urls: [URL(string: "https://optimism-rpc.unstoppable.money")!], headers: hsApiKeyHeaders),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Optimism",
                    rpcSource: .optimismRpcHttp(),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Omnia",
                    rpcSource: .pool(urls: [URL(string: "https://endpoints.omniatech.io/v1/op/mainnet/public")!]),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
            ]
        case .arbitrumOne:
            return [
                EvmSyncSource(
                    name: "Arbitrum",
                    rpcSource: .arbitrumOneRpcHttp(),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Omnia",
                    rpcSource: .pool(urls: [URL(string: "https://endpoints.omniatech.io/v1/arbitrum/one/public")!]),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
            ]
        case .gnosis:
            return [
                EvmSyncSource(
                    name: "Gnosis Chain",
                    rpcSource: .gnosisRpcHttp(),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Ankr",
                    rpcSource: .pool(urls: [URL(string: "https://rpc.ankr.com/gnosis")!]),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
            ]
        case .fantom:
            return [
                EvmSyncSource(
                    name: "Fantom Chain",
                    rpcSource: .fantomRpcHttp(),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Fantom Chain (Mirror)",
                    rpcSource: .pool(urls: [URL(string: "https://rpcapi.fantom.network/")!]),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Ankr",
                    rpcSource: .pool(urls: [URL(string: "https://rpc.ankr.com/fantom")!]),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
            ]
        case .base:
            return [
                EvmSyncSource(
                    name: "Unstoppable",
                    rpcSource: .pool(urls: [URL(string: "https://base-rpc.unstoppable.money")!], headers: hsApiKeyHeaders),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "dRPC",
                    rpcSource: .pool(urls: [URL(string: "https://base.drpc.org")!]),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Base",
                    rpcSource: .baseRpcHttp(),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Public node",
                    rpcSource: .pool(urls: [URL(string: "https://base-rpc.publicnode.com")!]),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
            ]
        case .zkSync:
            return [
                EvmSyncSource(
                    name: "ZKsync",
                    rpcSource: .zkSyncRpcHttp(),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
            ]
        case .robinhood:
            return [
                EvmSyncSource(
                    name: "Unstoppable",
                    rpcSource: .pool(urls: [URL(string: "https://robinhood-rpc.unstoppable.money")!], headers: hsApiKeyHeaders),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Robinhood Chain",
                    rpcSource: .pool(urls: [URL(string: "https://rpc.mainnet.chain.robinhood.com")!]),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
            ]
        case .arc:
            // The official rpc.mainnet.arc.io and its QuickNode mirror sit behind Cloudflare
            // geo-blocking, so keyless providers reachable everywhere come first.
            return [
                EvmSyncSource(
                    name: "PublicNode",
                    rpcSource: .pool(urls: [URL(string: "https://arc-rpc.publicnode.com")!]),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "dRPC",
                    rpcSource: .pool(urls: [URL(string: "https://arc.drpc.org")!, URL(string: "https://rpc.drpc.mainnet.arc.io")!]),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Blockdaemon",
                    rpcSource: .pool(urls: [URL(string: "https://rpc.blockdaemon.mainnet.arc.io")!]),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Arc",
                    rpcSource: .pool(urls: [URL(string: "https://rpc.mainnet.arc.io")!]),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
            ]
        case .tron:
            if testNetManager.testNetEnabled {
                return [
                    EvmSyncSource(
                        name: "TronGrid",
                        rpcSource: .pool(urls: [URL(string: "https://nile.trongrid.io/")!], auth: AppConfig.tronGridApiKeys.first),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                ]
            } else {
                return [
                    EvmSyncSource(
                        name: "Unstoppable",
                        rpcSource: .pool(urls: [URL(string: "https://tron-rpc.unstoppable.money")!], headers: hsApiKeyHeaders),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                    EvmSyncSource(
                        name: "Public node",
                        rpcSource: .pool(urls: [URL(string: "https://tron-rpc.publicnode.com")!]),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                ]
            }
        default:
            return []
        }
    }

    func customSyncSources(blockchainType: BlockchainType?) -> [EvmSyncSource] {
        do {
            let records: [EvmSyncSourceRecord]
            if let blockchainType {
                records = try evmSyncSourceStorage.records(blockchainTypeUid: blockchainType.uid)
            } else {
                records = try evmSyncSourceStorage.getAll()
            }

            return records.compactMap { record in
                let blockchainType = BlockchainType(uid: record.blockchainTypeUid)
                guard let url = URL(string: record.url), let scheme = url.scheme else {
                    return nil
                }

                let rpcSource: RpcSource

                switch scheme {
                case "http", "https": rpcSource = .pool(urls: [url], auth: record.auth)
                case "ws", "wss": rpcSource = .webSocket(url: url, auth: record.auth)
                default: return nil
                }

                return EvmSyncSource(
                    name: url.host ?? "",
                    rpcSource: rpcSource,
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                )
            }
        } catch {
            return []
        }
    }

    func allSyncSources(blockchainType: BlockchainType) -> [EvmSyncSource] {
        defaultSyncSources(blockchainType: blockchainType) + customSyncSources(blockchainType: blockchainType)
    }

    public func syncSource(blockchainType: BlockchainType) -> EvmSyncSource {
        let syncSources = allSyncSources(blockchainType: blockchainType)

        if let urlString = blockchainSettingsStorage.evmSyncSourceUrl(blockchainType: blockchainType),
           let syncSource = syncSources.first(where: { $0.rpcSource.url.absoluteString == urlString })
        {
            return syncSource
        }

        return syncSources[0]
    }

    public func httpSyncSource(blockchainType: BlockchainType) -> EvmSyncSource? {
        let syncSources = allSyncSources(blockchainType: blockchainType)

        if let urlString = blockchainSettingsStorage.evmSyncSourceUrl(blockchainType: blockchainType),
           let syncSource = syncSources.first(where: { $0.rpcSource.url.absoluteString == urlString }), syncSource.isHttp
        {
            return syncSource
        }

        return syncSources.first { $0.isHttp }
    }

    // MARK: Auto-Select

    /// The chains whose kit takes a pool of nodes and fails over between them.
    public func autoSelectSupported(blockchainType: BlockchainType) -> Bool {
        Self.autoSelectBlockchainTypes.contains(blockchainType)
    }

    /// An explicitly saved flag wins. Without one, Auto-Select is on while the chain is on its first predefined source,
    /// so a user who deliberately picked another source keeps it.
    public func autoSelectEnabled(blockchainType: BlockchainType) -> Bool {
        guard autoSelectSupported(blockchainType: blockchainType) else {
            return false
        }

        if let value = blockchainSettingsStorage.endpointAutoSelectValue(blockchainType: blockchainType) {
            return value
        }

        return syncSource(blockchainType: blockchainType) == defaultSyncSources(blockchainType: blockchainType).first
    }

    /// Every predefined, then every user-added HTTP node of the chain, each carrying only its own source's credentials.
    /// Spellings of one URL count once (`RpcNode.normalizedKey`); the first wins, so a predefined node keeps its credentials.
    func autoSelectNodes(blockchainType: BlockchainType) -> [RpcNode] {
        let predefinedNodes = defaultSyncSources(blockchainType: blockchainType).flatMap { $0.rpcNodes(isUserAdded: false) }
        // Custom sources are not stored per network, so with testnet on a user's mainnet node must not join the testnet pool
        let customNodes = testNetManager.testNetEnabled ? [] : customSyncSources(blockchainType: blockchainType).flatMap { $0.rpcNodes(isUserAdded: true) }

        return Self.uniqueNodes(predefinedNodes + customNodes)
    }

    private static func uniqueNodes(_ nodes: [RpcNode]) -> [RpcNode] {
        var seenKeys = Set<String>()
        return nodes.filter { seenKeys.insert($0.normalizedKey).inserted }
    }

    private func autoSelectRpcSource(blockchainType: BlockchainType) -> RpcSource? {
        guard autoSelectEnabled(blockchainType: blockchainType) else {
            return nil
        }

        let nodes = autoSelectNodes(blockchainType: blockchainType)
        return nodes.isEmpty ? nil : .httpPool(nodes: nodes)
    }

    /// The source a chain's kit is built with: the pool of all HTTP nodes in Auto-Select mode, else the selected source.
    public func kitRpcSource(blockchainType: BlockchainType) -> RpcSource {
        autoSelectRpcSource(blockchainType: blockchainType) ?? syncSource(blockchainType: blockchainType).rpcSource
    }

    /// The source for kit-less HTTP calls: the pool of all HTTP nodes in Auto-Select mode, else the selected HTTP source.
    public func httpRpcSource(blockchainType: BlockchainType) -> RpcSource? {
        autoSelectRpcSource(blockchainType: blockchainType) ?? httpSyncSource(blockchainType: blockchainType)?.rpcSource
    }

    /// The predefined HTTP nodes of the chain as one pool, each with its own source's credentials, for checks that must
    /// never reach a user-added node. Falls back to the first predefined source when none of them is HTTP.
    func predefinedHttpRpcSource(blockchainType: BlockchainType) -> RpcSource? {
        let defaultSources = defaultSyncSources(blockchainType: blockchainType)
        let nodes = Self.uniqueNodes(defaultSources.flatMap { $0.rpcNodes(isUserAdded: false) })

        return nodes.isEmpty ? defaultSources.first?.rpcSource : .httpPool(nodes: nodes)
    }

    func saveSelection(autoSelectEnabled: Bool, syncSource: EvmSyncSource, blockchainType: BlockchainType) {
        blockchainSettingsStorage.save(endpointAutoSelectEnabled: autoSelectEnabled, blockchainType: blockchainType)
        blockchainSettingsStorage.save(evmSyncSourceUrl: syncSource.rpcSource.url.absoluteString, blockchainType: blockchainType)
        syncSourceRelay.accept(blockchainType)
    }

    func saveSyncSource(blockchainType: BlockchainType, url: URL, auth: String?) {
        let record = EvmSyncSourceRecord(
            blockchainTypeUid: blockchainType.uid,
            url: url.absoluteString,
            auth: auth
        )

        try? evmSyncSourceStorage.save(record: record)

        // The live kit holds the previous pool
        if autoSelectEnabled(blockchainType: blockchainType) {
            syncSourceRelay.accept(blockchainType)
        }

        syncSourcesUpdatedRelay.accept(blockchainType)
    }

    func delete(syncSource: EvmSyncSource, blockchainType: BlockchainType) {
        let isCurrent = self.syncSource(blockchainType: blockchainType) == syncSource

        try? evmSyncSourceStorage.delete(blockchainTypeUid: blockchainType.uid, url: syncSource.rpcSource.url.absoluteString)

        // In Auto-Select mode the live kit holds the previous pool
        if isCurrent || autoSelectEnabled(blockchainType: blockchainType) {
            syncSourceRelay.accept(blockchainType)
        }

        syncSourcesUpdatedRelay.accept(blockchainType)
    }
}

extension EvmSyncSourceManager {
    var customSources: [EvmSyncSourceRecord] {
        (try? evmSyncSourceStorage.getAll()) ?? []
    }

    var selectedSources: [SelectedSource] {
        Self.syncSourceBlockchainTypes
            .map { type in
                SelectedSource(
                    blockchainTypeUid: type.uid,
                    url: syncSource(blockchainType: type).rpcSource.url.absoluteString
                )
            }
    }

    var autoSelectSettings: [AutoSelect] {
        Self.autoSelectBlockchainTypes
            .map { type in
                AutoSelect(blockchainTypeUid: type.uid, enabled: autoSelectEnabled(blockchainType: type))
            }
    }
}

extension EvmSyncSourceManager {
    func decrypt(sources: [CustomSyncSource], passphrase: String) throws -> [EvmSyncSourceRecord] {
        try sources.map { source in
            let auth = try source.auth
                .flatMap { try $0.decrypt(passphrase: passphrase) }
                .flatMap { String(data: $0, encoding: .utf8) }

            return EvmSyncSourceRecord(
                blockchainTypeUid: source.blockchainTypeUid,
                url: source.url,
                auth: auth
            )
        }
    }

    func encrypt(sources: [EvmSyncSourceRecord], passphrase: String) throws -> [CustomSyncSource] {
        try sources.map { source in
            let crypto = try source.auth
                .flatMap { $0.isEmpty ? nil : $0 }
                .flatMap { $0.data(using: .utf8) }
                .flatMap { try BackupCrypto.encrypt(data: $0, passphrase: passphrase) }

            return CustomSyncSource(
                blockchainTypeUid: source.blockchainTypeUid,
                url: source.url,
                auth: crypto
            )
        }
    }
}

extension EvmSyncSourceManager {
    func restore(selected: [SelectedSource], custom: [EvmSyncSourceRecord], autoSelect: [AutoSelect]? = nil) {
        var blockchainTypes = Set<BlockchainType>()
        // Chains whose live kit must be rebuilt, each notified once after all writes
        var changedSyncSourceTypes = Set<BlockchainType>()

        for source in custom {
            blockchainTypes.insert(BlockchainType(uid: source.blockchainTypeUid))
            try? evmSyncSourceStorage.save(record: source)
        }

        for source in selected {
            let blockchainType = BlockchainType(uid: source.blockchainTypeUid)
            if let syncSource = allSyncSources(blockchainType: blockchainType)
                .first(where: { $0.rpcSource.url.absoluteString == source.url })
            {
                blockchainSettingsStorage.save(evmSyncSourceUrl: syncSource.rpcSource.url.absoluteString, blockchainType: blockchainType)
                changedSyncSourceTypes.insert(blockchainType)
            }
        }

        // A backup without the field must not override the device setting
        for setting in autoSelect ?? [] {
            let blockchainType = BlockchainType(uid: setting.blockchainTypeUid)

            // Unknown or unsupported chains in the backup are ignored without writing a row or firing a relay
            guard autoSelectSupported(blockchainType: blockchainType) else {
                continue
            }

            blockchainSettingsStorage.save(endpointAutoSelectEnabled: setting.enabled, blockchainType: blockchainType)
            changedSyncSourceTypes.insert(blockchainType)
        }

        // In Auto-Select mode the live kit holds the pool without the restored custom nodes
        for blockchainType in blockchainTypes where autoSelectSupported(blockchainType: blockchainType) && autoSelectEnabled(blockchainType: blockchainType) {
            changedSyncSourceTypes.insert(blockchainType)
        }

        for blockchainType in changedSyncSourceTypes {
            syncSourceRelay.accept(blockchainType)
        }

        for blockchainType in blockchainTypes {
            syncSourcesUpdatedRelay.accept(blockchainType)
        }
    }
}

extension EvmSyncSourceManager {
    struct SelectedSource: Codable {
        let blockchainTypeUid: String
        let url: String

        enum CodingKeys: String, CodingKey {
            case blockchainTypeUid = "blockchain_type_id"
            case url
        }
    }

    struct CustomSyncSource: Codable {
        let blockchainTypeUid: String
        let url: String
        let auth: BackupCrypto?

        enum CodingKeys: String, CodingKey {
            case blockchainTypeUid = "blockchain_type_id"
            case url
            case auth
        }
    }

    struct AutoSelect: Codable {
        let blockchainTypeUid: String
        let enabled: Bool

        enum CodingKeys: String, CodingKey {
            case blockchainTypeUid = "blockchain_type_id"
            case enabled
        }
    }

    struct SyncSourceBackup: Codable {
        let selected: [SelectedSource]
        let custom: [CustomSyncSource]
        let autoSelect: [AutoSelect]?

        enum CodingKeys: String, CodingKey {
            case selected
            case custom
            case autoSelect = "auto_select"
        }

        init(selected: [SelectedSource], custom: [CustomSyncSource], autoSelect: [AutoSelect]? = nil) {
            self.selected = selected
            self.custom = custom
            self.autoSelect = autoSelect
        }

        /// A malformed `auto_select` (e.g. written by another platform) is dropped instead of failing the whole section.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            selected = try container.decode([SelectedSource].self, forKey: .selected)
            custom = try container.decode([CustomSyncSource].self, forKey: .custom)
            autoSelect = try? container.decodeIfPresent([AutoSelect].self, forKey: .autoSelect)
        }
    }
}
