import Combine
import Foundation
import MarketKit
import NearKit
import WalletCore

class NearNodeManager {
    // stored keys: values must not change
    private static let mainNetKey = "near-node"
    private static let testNetKey = "near-node-testnet"

    private let blockchainSettingsStorage: BlockchainSettingsStorage
    private let nodeUpdatedSubject = PassthroughSubject<BlockchainType, Never>()

    init(blockchainSettingsStorage: BlockchainSettingsStorage) {
        self.blockchainSettingsStorage = blockchainSettingsStorage
    }
}

extension NearNodeManager {
    var nodeUpdatedPublisher: AnyPublisher<BlockchainType, Never> {
        nodeUpdatedSubject.eraseToAnyPublisher()
    }

    func allNodes(network: NearKit.Network) -> [NearNode] {
        NearNode.defaultNodes(network: network)
    }

    func node(network: NearKit.Network) -> NearNode {
        let nodes = allNodes(network: network)

        if let urlString = blockchainSettingsStorage.value(blockchainType: .near, key: Self.key(network: network)),
           let node = nodes.first(where: { $0.url.absoluteString == urlString })
        {
            return node
        }

        return nodes[0]
    }

    func setCurrent(node: NearNode, network: NearKit.Network) {
        blockchainSettingsStorage.save(value: node.url.absoluteString, blockchainType: .near, key: Self.key(network: network))
        nodeUpdatedSubject.send(.near)
    }

    private static func key(network: NearKit.Network) -> String {
        network.isMainNet ? mainNetKey : testNetKey
    }

    /// the selected node leads, the others stay behind it as the kit's failover
    func rpcUrls(network: NearKit.Network) -> [URL] {
        let selected = node(network: network).url
        return [selected] + network.rpcUrls.filter { $0 != selected }
    }
}
