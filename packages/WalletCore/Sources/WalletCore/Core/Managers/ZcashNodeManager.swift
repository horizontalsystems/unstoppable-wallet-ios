import Combine
import Foundation
import MarketKit
import ZODLSwiftWalletSDK

public class ZcashNodeManager {
    private let testNetManager: TestNetManager
    private let blockchainSettingsStorage: BlockchainSettingsStorage
    private let zcashNodeStorage: ZcashNodeStorage
    let nu8ActivationManager: ZcashNu8ActivationManager

    // senders are user/restore flows — effectively serialized, honoring the send() contract
    private let nodeUpdatedSubject = PassthroughSubject<BlockchainType, Never>()
    private let nodesUpdatedSubject = PassthroughSubject<BlockchainType, Never>()

    init(testNetManager: TestNetManager, blockchainSettingsStorage: BlockchainSettingsStorage, zcashNodeStorage: ZcashNodeStorage, nu8ActivationManager: ZcashNu8ActivationManager) {
        self.testNetManager = testNetManager
        self.blockchainSettingsStorage = blockchainSettingsStorage
        self.zcashNodeStorage = zcashNodeStorage
        self.nu8ActivationManager = nu8ActivationManager
    }

    private func saveCurrent(nodeUrl: URL, blockchainType: BlockchainType) {
        blockchainSettingsStorage.save(zcashNodeUrl: nodeUrl.absoluteString, blockchainType: blockchainType)
        nodeUpdatedSubject.send(blockchainType)
    }

    private func defaultNodes(blockchainType: BlockchainType) -> [ZcashNode] {
        switch blockchainType {
        case .zcash:
            return testNetManager.testNetEnabled ? ZcashNode.defaultTestnetNodes : ZcashNode.defaultNodes
        default:
            return []
        }
    }
}

extension ZcashNodeManager {
    var nodeUpdatedPublisher: AnyPublisher<BlockchainType, Never> {
        nodeUpdatedSubject.eraseToAnyPublisher()
    }

    var nodesUpdatedPublisher: AnyPublisher<BlockchainType, Never> {
        nodesUpdatedSubject.eraseToAnyPublisher()
    }

    func customNodes(blockchainType: BlockchainType) -> [ZcashNode] {
        do {
            let records = try zcashNodeStorage.records(blockchainTypeUid: blockchainType.uid)
            return records.compactMap { record in
                guard let parsed = URLComponents(string: record.url),
                      let scheme = parsed.scheme?.lowercased(), [ /* "http", */ "https"].contains(scheme), // disable http:
                      let host = parsed.host?.lowercased(), !host.isEmpty,
                      parsed.user == nil, parsed.password == nil,
                      parsed.path.isEmpty || parsed.path == "/",
                      parsed.query == nil, parsed.fragment == nil
                else {
                    return nil
                }
                let port = parsed.port ?? 443
                guard (1 ... 65535).contains(port) else {
                    return nil
                }

                var components = URLComponents()
                components.scheme = scheme
                components.host = host
                components.port = port

                guard let url = components.url else {
                    return nil
                }

                return ZcashNode(name: host, url: url)
            }
        } catch {
            return []
        }
    }

    func defaultAndCustomNodes(blockchainType: BlockchainType) -> ([ZcashNode], [ZcashNode]) {
        let defaultNodes = defaultNodes(blockchainType: blockchainType)
        let customNodes = customNodes(blockchainType: blockchainType)

        let filteredCustom = customNodes.filter { custom in
            !defaultNodes.contains(where: { $0.url.absoluteString == custom.url.absoluteString })
        }

        return (defaultNodes, filteredCustom)
    }

    func allNodes(blockchainType: BlockchainType) -> [ZcashNode] {
        let (defaultNodes, customNodes) = defaultAndCustomNodes(blockchainType: blockchainType)
        return defaultNodes + customNodes
    }

    func node(blockchainType: BlockchainType) -> ZcashNode {
        let nodes = allNodes(blockchainType: blockchainType)

        if let urlString = blockchainSettingsStorage.zcashNodeUrl(blockchainType: blockchainType),
           let node = nodes.first(where: { $0.url.absoluteString == urlString })
        {
            return node
        }

        return nodes[0]
    }

    func setCurrent(node: ZcashNode, blockchainType: BlockchainType) {
        saveCurrent(nodeUrl: node.url, blockchainType: blockchainType)
    }

    func addNew(blockchainType: BlockchainType, url: URL) throws {
        let record = ZcashNodeRecord(blockchainTypeUid: blockchainType.uid, url: url.absoluteString)
        try zcashNodeStorage.save(record: record)

        nodesUpdatedSubject.send(blockchainType)
    }

    func delete(node: ZcashNode, blockchainType: BlockchainType) throws {
        let isCurrent = self.node(blockchainType: blockchainType) == node
        try zcashNodeStorage.delete(blockchainTypeUid: blockchainType.uid, url: node.url.absoluteString)

        if isCurrent {
            nodeUpdatedSubject.send(blockchainType)
        }

        nodesUpdatedSubject.send(blockchainType)
    }
}

extension ZcashNodeManager {
    // Self-reported estimate this far above served blocks = still catching up; Android-parity
    // 10 blocks at 75s, kept in seconds since NU7 shortens blocks to 25s. SDK's evaluateBestOf
    // allows 6h — raise if probes filter everyone out.
    private static let syncedThresholdSeconds: TimeInterval = 750

    var autoSelectEnabled: Bool {
        get { blockchainSettingsStorage.endpointAutoSelectEnabled(blockchainType: .zcash) }
        set { blockchainSettingsStorage.save(endpointAutoSelectEnabled: newValue, blockchainType: .zcash) }
    }

    // Persist without firing nodeUpdatedSubject: the auto-select engine has already switched the
    // live adapter itself, so the subject's adapter-switch path must not run a second time.
    func persistCurrent(node: ZcashNode, blockchainType: BlockchainType) {
        blockchainSettingsStorage.save(zcashNodeUrl: node.url.absoluteString, blockchainType: blockchainType)
    }

    // One probe serves both consumers: settings-screen badges and the auto-select policy.
    // nil responseTime = unreachable or failed chain validation — the selector skips those.
    func pingNodes(blockchainType: BlockchainType) async -> [NodeAutoSelector.PingResult] {
        let nodes = allNodes(blockchainType: blockchainType)
        let validated = await validatedProbe(nodes: nodes)

        return nodes.map { node in
            let probe = validated.first { $0.node == node }
            return NodeAutoSelector.PingResult(
                id: node.url.absoluteString,
                responseTime: probe?.responseTime,
                height: probe.map { UInt64(max(0, $0.height)) } ?? 0
            )
        }
    }

    private func validatedProbe(nodes: [ZcashNode]) async -> [(node: ZcashNode, responseTime: TimeInterval, height: BlockHeight)] {
        let network = ZcashNetworkBuilder.network(for: testNetManager.testNetEnabled ? .testnet : .mainnet)
        let expectedChainName = network.networkType == .mainnet ? "main" : "test"
        let expectedSaplingActivation = network.constants.saplingActivationHeight
        let spacing = TargetBlockSpacing(network: network)

        let results = await SDKSynchronizer.pingEndpoints(nodes.map { ZcashAdapter.endpoint(url: $0.url) })

        return results.compactMap { result in
            guard result.chainName == expectedChainName else { return nil }
            guard result.saplingActivationHeight == expectedSaplingActivation else { return nil }
            guard let remoteBranchID = ConsensusBranchID.fromString(result.consensusBranchID),
                  remoteBranchID == SDKSynchronizer.consensusBranchID(at: result.blockHeight, networkType: network.networkType)
            else { return nil }
            guard spacing.seconds(from: result.blockHeight, to: result.estimatedHeight) < Self.syncedThresholdSeconds else { return nil }
            guard let node = nodes.first(where: { node in
                node.url.host == result.endpoint.host && (node.url.port ?? 443) == result.endpoint.port
            }) else { return nil }

            return (node: node, responseTime: result.responseTime, height: result.blockHeight)
        }
    }

    // NU8 bridge, at startup and on a stalled sync: ask the two NU8 hosts while the height is not
    // compiled in.
    func refreshNu8ActivationHeight() async {
        let networkType: NetworkType = testNetManager.testNetEnabled ? .testnet : .mainnet
        let hosts = nu8ActivationManager.hosts(networkType: networkType)
        guard !hosts.isEmpty else { return }

        let endpoints = hosts.map { LightWalletEndpoint(address: $0, port: 443) }
        let results = await SDKSynchronizer.pingEndpoints(endpoints)
        nu8ActivationManager.observe(results: results, networkType: networkType)
    }

    var customNodeRecords: [ZcashNodeRecord] {
        (try? zcashNodeStorage.getAll()) ?? []
    }

    var selectedNodes: [SelectedNode] {
        let type = BlockchainType.zcash
        return [
            SelectedNode(
                blockchainTypeUid: type.uid,
                url: node(blockchainType: type).url.absoluteString
            ),
        ]
    }
}

extension ZcashNodeManager {
    func encode(nodes: [ZcashNodeRecord]) -> [CustomNode] {
        nodes.map { node in
            CustomNode(blockchainTypeUid: node.blockchainTypeUid, url: node.url)
        }
    }

    func decode(nodes: [CustomNode]) -> [ZcashNodeRecord] {
        nodes.map { node in
            ZcashNodeRecord(blockchainTypeUid: node.blockchainTypeUid, url: node.url)
        }
    }
}

extension ZcashNodeManager {
    func restore(selected: [SelectedNode], custom: [ZcashNodeRecord], autoSelect: Bool?) {
        if let autoSelect {
            autoSelectEnabled = autoSelect
        }
        restore(selected: selected, custom: custom)
    }

    func restore(selected: [SelectedNode], custom: [ZcashNodeRecord]) {
        var blockchainTypes = Set<BlockchainType>()
        for node in custom {
            blockchainTypes.insert(BlockchainType(uid: node.blockchainTypeUid))
            try? zcashNodeStorage.save(record: node)
        }

        for selectedNode in selected {
            let blockchainType = BlockchainType(uid: selectedNode.blockchainTypeUid)
            if let node = allNodes(blockchainType: blockchainType)
                .first(where: { $0.url.absoluteString == selectedNode.url })
            {
                saveCurrent(nodeUrl: node.url, blockchainType: blockchainType)
            }
        }

        for blockchainType in blockchainTypes {
            nodeUpdatedSubject.send(blockchainType)
        }
    }
}

extension ZcashNodeManager {
    struct SelectedNode: Codable {
        let blockchainTypeUid: String
        let url: String

        enum CodingKeys: String, CodingKey {
            case blockchainTypeUid = "blockchain_type_id"
            case url
        }
    }

    struct CustomNode: Codable {
        let blockchainTypeUid: String
        let url: String

        enum CodingKeys: String, CodingKey {
            case blockchainTypeUid = "blockchain_type_id"
            case url
        }
    }

    struct NodeBackup: Codable {
        let selected: [SelectedNode]
        let custom: [CustomNode]
        // nullable: a backup made before the field existed must not override the device setting
        let autoSelect: Bool?

        enum CodingKeys: String, CodingKey {
            case selected
            case custom
            case autoSelect = "auto_select"
        }
    }
}
