import Combine
import Foundation
import MarketKit
import WalletCore
import XrpKit

/// Node selection for the XRP Ledger, in the `ZcashNodeManager` form minus the two parts XRP does
/// not have: no custom nodes and no auto-select. Android ships no node UI at all, so the screen
/// only reorders the kit's own failover list.
class XrpNodeManager {
    // stored keys: values must not change. Separate keys per network: the two node lists share no URL, so one
    // key would let a testnet pick silently overwrite the mainnet one and drop the user back on the default node.
    private static let mainNetKey = "xrp-node"
    private static let testNetKey = "xrp-node-testnet"

    private let blockchainSettingsStorage: BlockchainSettingsStorage

    /// senders are user flows on the settings screen — effectively serialized
    private let nodeUpdatedSubject = PassthroughSubject<BlockchainType, Never>()

    init(blockchainSettingsStorage: BlockchainSettingsStorage) {
        self.blockchainSettingsStorage = blockchainSettingsStorage
    }
}

extension XrpNodeManager {
    var nodeUpdatedPublisher: AnyPublisher<BlockchainType, Never> {
        nodeUpdatedSubject.eraseToAnyPublisher()
    }

    func allNodes(network: XrpKit.Network) -> [XrpNode] {
        XrpNode.defaultNodes(network: network)
    }

    /// The stored choice for this network, or the kit's first node. Each network keeps its own
    /// choice, so switching testnet on and off does not lose either.
    func node(network: XrpKit.Network) -> XrpNode {
        let nodes = allNodes(network: network)

        if let urlString = blockchainSettingsStorage.value(blockchainType: .xrp, key: Self.key(network: network)),
           let node = nodes.first(where: { $0.url.absoluteString == urlString })
        {
            return node
        }

        return nodes[0]
    }

    func setCurrent(node: XrpNode, network: XrpKit.Network) {
        blockchainSettingsStorage.save(value: node.url.absoluteString, blockchainType: .xrp, key: Self.key(network: network))
        nodeUpdatedSubject.send(.xrp)
    }

    private static func key(network: XrpKit.Network) -> String {
        network.isMainNet ? mainNetKey : testNetKey
    }

    /// The chosen node leads the list the kit is given; the others stay behind it as fallbacks, so
    /// a node-local outage does not freeze the wallet (kit `RpcApiProvider` rotation).
    func rpcUrls(network: XrpKit.Network) -> [URL] {
        let selected = node(network: network).url
        return [selected] + network.rpcUrls.filter { $0 != selected }
    }
}
