import EvmKit
import Foundation
import TronKit

/// Turns the sync source manager's `EvmKit.RpcSource` for Tron into the `TronKit.RpcSource` the Tron kit is built with.
enum TronRpcSourceFactory {
    /// A pool keeps its order; each node carries only its own credentials. A node at a TronGrid URL becomes the network's
    /// official TronGrid node with the app's TronGrid API keys, so those keys can only ever go to the official host.
    static func rpcSource(evmRpcSource: EvmKit.RpcSource, network: TronKit.Network, tronGridApiKeys: [String]) -> TronKit.RpcSource {
        switch evmRpcSource {
        case let .httpPool(nodes):
            let tronNodes = nodes.map { tronNode(node: $0, network: network, tronGridApiKeys: tronGridApiKeys) }
            return TronKit.RpcSource(nodes: uniqueNodes(tronNodes))
        case let .webSocket(url, _):
            return TronKit.RpcSource(urls: [url])
        }
    }

    private static func tronNode(node: EvmKit.RpcNode, network: TronKit.Network, tronGridApiKeys: [String]) -> TronKit.RpcNode {
        if node.url.absoluteString.contains("trongrid") {
            return TronKit.RpcNode.tronGrid(network: network, apiKeys: tronGridApiKeys, isUserAdded: node.isUserAdded)
        }

        return TronKit.RpcNode(url: node.url, apiKeys: [], auth: node.auth, headers: node.headers, isUserAdded: node.isUserAdded)
    }

    /// Spellings of one URL count once; the first wins. Needed because every TronGrid spelling maps to the one official node.
    private static func uniqueNodes(_ nodes: [TronKit.RpcNode]) -> [TronKit.RpcNode] {
        var seenKeys = Set<String>()
        return nodes.filter { seenKeys.insert($0.normalizedKey).inserted }
    }
}
