import Combine
import Foundation
import MarketKit
import WalletCore

/// A node a Zano wallet can sync with.
public struct ZanoNode: Equatable, Sendable {
    public let name: String
    public let url: URL
}

class ZanoNodeManager {
    /// The `BlockchainSettingsStorage` key of the selected node's URL. `SettingsBackupWireFormatTests` copies this value.
    private static let nodeKey = "zano-node"

    private let blockchainSettingsStorage: BlockchainSettingsStorage
    private let zanoNodeStorage: ZanoNodeStorage

    private let nodeSubject = PassthroughSubject<BlockchainType, Never>()
    private let nodesUpdatedSubject = PassthroughSubject<BlockchainType, Never>()

    init(blockchainSettingsStorage: BlockchainSettingsStorage, zanoNodeStorage: ZanoNodeStorage) {
        self.blockchainSettingsStorage = blockchainSettingsStorage
        self.zanoNodeStorage = zanoNodeStorage
    }

    private func saveCurrent(nodeUrl: URL, blockchainType: BlockchainType) {
        blockchainSettingsStorage.save(value: nodeUrl.absoluteString, blockchainType: blockchainType, key: Self.nodeKey)
        nodeSubject.send(blockchainType)
    }

    private func defaultNodes(blockchainType: BlockchainType) -> [ZanoNode] {
        switch blockchainType {
        case .zano:
            return [
                ZanoNode(name: "zano.unstoppable.money", url: URL(string: "https://zano.unstoppable.money:443")!),
                ZanoNode(name: "node.zano.org", url: URL(string: "https://node.zano.org:443")!),
                ZanoNode(name: "37.27.100.59", url: URL(string: "http://37.27.100.59:10500")!),
            ]
        default:
            return []
        }
    }
}

extension ZanoNodeManager {
    /// Emits the blockchain whose selected node changed, on the thread that changed it.
    var nodePublisher: AnyPublisher<BlockchainType, Never> {
        nodeSubject.eraseToAnyPublisher()
    }

    /// Emits after a custom node is added or deleted, on the thread that did it.
    var nodesUpdatedPublisher: AnyPublisher<BlockchainType, Never> {
        nodesUpdatedSubject.eraseToAnyPublisher()
    }

    func customNodes(blockchainType: BlockchainType) -> [ZanoNode] {
        do {
            let records = try zanoNodeStorage.records(blockchainTypeUid: blockchainType.uid)
            return records.compactMap { record in
                guard let url = URL(string: record.url) else { return nil }
                return ZanoNode(name: url.host ?? "", url: url)
            }
        } catch {
            return []
        }
    }

    func defaultAndCustomNodes(blockchainType: BlockchainType) -> ([ZanoNode], [ZanoNode]) {
        let defaultNodes = defaultNodes(blockchainType: blockchainType)
        let customNodes = customNodes(blockchainType: blockchainType)

        let filteredCustom = customNodes.filter { custom in
            !defaultNodes.contains(where: { $0.url.absoluteString == custom.url.absoluteString })
        }

        return (defaultNodes, filteredCustom)
    }

    func allNodes(blockchainType: BlockchainType) -> [ZanoNode] {
        let (defaultNodes, customNodes) = defaultAndCustomNodes(blockchainType: blockchainType)
        return defaultNodes + customNodes
    }

    func node(blockchainType: BlockchainType) -> ZanoNode {
        let nodes = allNodes(blockchainType: blockchainType)

        if let urlString = blockchainSettingsStorage.value(blockchainType: blockchainType, key: Self.nodeKey),
           let node = nodes.first(where: { $0.url.absoluteString == urlString })
        {
            return node
        }

        return nodes[0]
    }

    func setCurrent(node: ZanoNode, blockchainType: BlockchainType) {
        saveCurrent(nodeUrl: node.url, blockchainType: blockchainType)
    }

    func addNew(blockchainType: BlockchainType, url: URL) {
        let record = ZanoNodeRecord(blockchainTypeUid: blockchainType.uid, url: url.absoluteString)
        try? zanoNodeStorage.save(record: record)

        nodesUpdatedSubject.send(blockchainType)
    }

    func delete(node: ZanoNode, blockchainType: BlockchainType) {
        let isCurrent = self.node(blockchainType: blockchainType) == node
        try? zanoNodeStorage.delete(blockchainTypeUid: blockchainType.uid, url: node.url.absoluteString)

        if isCurrent {
            nodeSubject.send(blockchainType)
        }

        nodesUpdatedSubject.send(blockchainType)
    }
}

extension ZanoNodeManager {
    var customNodeRecords: [ZanoNodeRecord] {
        (try? zanoNodeStorage.getAll()) ?? []
    }

    var selectedNodes: [SelectedNode] {
        let type = BlockchainType.zano
        return [
            SelectedNode(
                blockchainTypeUid: type.uid,
                url: node(blockchainType: type).url.absoluteString
            ),
        ]
    }
}

extension ZanoNodeManager {
    func encode(nodes: [ZanoNodeRecord]) -> [CustomNode] {
        nodes.map { node in
            CustomNode(blockchainTypeUid: node.blockchainTypeUid, url: node.url)
        }
    }

    func decode(nodes: [CustomNode]) -> [ZanoNodeRecord] {
        nodes.map { node in
            ZanoNodeRecord(blockchainTypeUid: node.blockchainTypeUid, url: node.url)
        }
    }
}

extension ZanoNodeManager {
    func restore(selected: [SelectedNode], custom: [ZanoNodeRecord]) {
        var blockchainTypes = Set<BlockchainType>()
        for node in custom {
            blockchainTypes.insert(BlockchainType(uid: node.blockchainTypeUid))
            try? zanoNodeStorage.save(record: node)
        }

        for node in selected {
            let blockchainType = BlockchainType(uid: node.blockchainTypeUid)
            if let zanoNode = allNodes(blockchainType: blockchainType)
                .first(where: { $0.url.absoluteString == node.url })
            {
                saveCurrent(nodeUrl: zanoNode.url, blockchainType: blockchainType)
            }
        }

        for blockchainType in blockchainTypes {
            nodeSubject.send(blockchainType)
        }
    }
}

extension ZanoNodeManager {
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
    }
}
