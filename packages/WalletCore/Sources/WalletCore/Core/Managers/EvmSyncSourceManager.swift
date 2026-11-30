import EvmKit
import Foundation
import MarketKit
import RxRelay
import RxSwift

public class EvmSyncSourceManager {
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
                        rpcSource: .http(urls: [URL(string: "https://ethereum-sepolia-rpc.publicnode.com")!], auth: nil),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                    EvmSyncSource(
                        name: "BlocksDecoded Sepolia",
                        rpcSource: .http(urls: [URL(string: "\(AppConfig.marketApiUrl)/v1/ethereum-rpc/sepolia")!], auth: nil, headers: hsApiKeyHeaders),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                ]
            } else {
                return [
                    EvmSyncSource(
                        name: "Unstoppable",
                        rpcSource: .http(urls: [URL(string: "https://ethereum-rpc.unstoppable.money")!], auth: nil, headers: hsApiKeyHeaders),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                    EvmSyncSource(
                        name: "LlamaNodes",
                        rpcSource: .http(urls: [URL(string: "https://eth.llamarpc.com")!], auth: nil),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                ]
            }
        case .binanceSmartChain:
            if testNetManager.testNetEnabled {
                return [
                    EvmSyncSource(
                        name: "Binance TestNet",
                        rpcSource: .http(urls: [URL(string: "https://data-seed-prebsc-1-s1.binance.org:8545")!], auth: nil),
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
                        rpcSource: .http(urls: [URL(string: "https://unstoppable.bsc.blockrazor.xyz")!], auth: nil),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                    EvmSyncSource(
                        name: "48club",
                        rpcSource: .http(urls: [URL(string: "https://unstoppable.rpc.48.club")!], auth: nil),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                    EvmSyncSource(
                        name: "BSC RPC",
                        rpcSource: .bscRpcHttp(),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                    EvmSyncSource(
                        name: "Omnia",
                        rpcSource: .http(urls: [URL(string: "https://endpoints.omniatech.io/v1/bsc/mainnet/public")!], auth: nil),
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
                    rpcSource: .http(urls: [URL(string: "https://polygon.llamarpc.com")!], auth: nil),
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
                    rpcSource: .http(urls: [URL(string: "https://avalanche-evm.publicnode.com")!], auth: nil),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
            ]
        case .optimism:
            return [
                EvmSyncSource(
                    name: "Unstoppable",
                    rpcSource: .http(urls: [URL(string: "https://optimism-rpc.unstoppable.money")!], auth: nil, headers: hsApiKeyHeaders),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Optimism",
                    rpcSource: .optimismRpcHttp(),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Omnia",
                    rpcSource: .http(urls: [URL(string: "https://endpoints.omniatech.io/v1/op/mainnet/public")!], auth: nil),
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
                    rpcSource: .http(urls: [URL(string: "https://endpoints.omniatech.io/v1/arbitrum/one/public")!], auth: nil),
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
                    rpcSource: .http(urls: [URL(string: "https://rpc.ankr.com/gnosis")!], auth: nil),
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
                    rpcSource: .http(urls: [URL(string: "https://rpcapi.fantom.network/")!], auth: nil),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Ankr",
                    rpcSource: .http(urls: [URL(string: "https://rpc.ankr.com/fantom")!], auth: nil),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
            ]
        case .base:
            return [
                EvmSyncSource(
                    name: "Unstoppable",
                    rpcSource: .http(urls: [URL(string: "https://base-rpc.unstoppable.money")!], auth: nil, headers: hsApiKeyHeaders),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "dRPC",
                    rpcSource: .http(urls: [URL(string: "https://base.drpc.org")!], auth: nil),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Base",
                    rpcSource: .baseRpcHttp(),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Public node",
                    rpcSource: .http(urls: [URL(string: "https://base-rpc.publicnode.com")!], auth: nil),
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
                    rpcSource: .http(urls: [URL(string: "https://robinhood-rpc.unstoppable.money")!], auth: nil, headers: hsApiKeyHeaders),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Robinhood Chain",
                    rpcSource: .http(urls: [URL(string: "https://rpc.mainnet.chain.robinhood.com")!], auth: nil),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
            ]
        case .arc:
            // The official rpc.mainnet.arc.io and its QuickNode mirror sit behind Cloudflare
            // geo-blocking, so keyless providers reachable everywhere come first.
            return [
                EvmSyncSource(
                    name: "PublicNode",
                    rpcSource: .http(urls: [URL(string: "https://arc-rpc.publicnode.com")!], auth: nil),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "dRPC",
                    rpcSource: .http(urls: [URL(string: "https://arc.drpc.org")!, URL(string: "https://rpc.drpc.mainnet.arc.io")!], auth: nil),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Blockdaemon",
                    rpcSource: .http(urls: [URL(string: "https://rpc.blockdaemon.mainnet.arc.io")!], auth: nil),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
                EvmSyncSource(
                    name: "Arc",
                    rpcSource: .http(urls: [URL(string: "https://rpc.mainnet.arc.io")!], auth: nil),
                    transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                ),
            ]
        case .tron:
            if testNetManager.testNetEnabled {
                return [
                    EvmSyncSource(
                        name: "TronGrid",
                        rpcSource: .http(urls: [URL(string: "https://nile.trongrid.io/")!], auth: AppConfig.tronGridApiKeys.first),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                ]
            } else {
                return [
                    EvmSyncSource(
                        name: "Unstoppable",
                        rpcSource: .http(urls: [URL(string: "https://tron-rpc.unstoppable.money")!], auth: nil, headers: hsApiKeyHeaders),
                        transactionSource: defaultTransactionSource(blockchainType: blockchainType)
                    ),
                    EvmSyncSource(
                        name: "Public node",
                        rpcSource: .http(urls: [URL(string: "https://tron-rpc.publicnode.com")!], auth: nil),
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
                case "http", "https": rpcSource = .http(urls: [url], auth: record.auth)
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

    func saveCurrent(syncSource: EvmSyncSource, blockchainType: BlockchainType) {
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

        syncSourcesUpdatedRelay.accept(blockchainType)
    }

    func delete(syncSource: EvmSyncSource, blockchainType: BlockchainType) {
        let isCurrent = self.syncSource(blockchainType: blockchainType) == syncSource

        try? evmSyncSourceStorage.delete(blockchainTypeUid: blockchainType.uid, url: syncSource.rpcSource.url.absoluteString)

        if isCurrent {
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
        (EvmBlockchainManager.blockchainTypes + [BlockchainType.tron])
            .map { type in
                SelectedSource(
                    blockchainTypeUid: type.uid,
                    url: syncSource(blockchainType: type).rpcSource.url.absoluteString
                )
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
    func restore(selected: [SelectedSource], custom: [EvmSyncSourceRecord]) {
        var blockchainTypes = Set<BlockchainType>()
        for source in custom {
            blockchainTypes.insert(BlockchainType(uid: source.blockchainTypeUid))
            try? evmSyncSourceStorage.save(record: source)
        }

        for source in selected {
            let blockchainType = BlockchainType(uid: source.blockchainTypeUid)
            if let syncSource = allSyncSources(blockchainType: blockchainType)
                .first(where: { $0.rpcSource.url.absoluteString == source.url })
            {
                saveCurrent(syncSource: syncSource, blockchainType: blockchainType)
            }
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

    struct SyncSourceBackup: Codable {
        let selected: [SelectedSource]
        let custom: [CustomSyncSource]
    }
}
