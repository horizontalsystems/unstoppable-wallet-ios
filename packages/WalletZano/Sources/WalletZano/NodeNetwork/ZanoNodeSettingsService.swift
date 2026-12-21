import Combine
import Foundation
import MarketKit
import WalletCore

/// The outcome of adding a node by its URL.
public enum ZanoNodeAddResult: Sendable {
    /// The URL passed the checks and was handed to storage; a storage failure is not reported, and the node then does
    /// not appear in `nodes()`.
    case added
    /// The text is not an http or https URL with a host.
    case invalidUrl
    /// A built-in or own node already has this URL.
    case exists
}

/// The Zano node selection, for the host's node screen and its Blockchain settings row. Meant for the main thread: it
/// is not `Sendable` and must not be captured by a `Task`, and `nodesUpdatedPublisher` emits on the thread that made the
/// change, so subscribers hop to main. Stateless: every access to `ZanoPlugin.nodeSettings` gives a new instance.
public final class ZanoNodeSettingsService {
    private let nodeManager: ZanoNodeManager

    init(nodeManager: ZanoNodeManager) {
        self.nodeManager = nodeManager
    }

    /// The built-in nodes and the user's own; an own node that repeats a built-in one is left out.
    public func nodes() -> (defaultNodes: [ZanoNode], customNodes: [ZanoNode]) {
        nodeManager.defaultAndCustomNodes(blockchainType: .zano)
    }

    /// The node the Zano kit connects to.
    public var currentNode: ZanoNode {
        nodeManager.node(blockchainType: .zano)
    }

    /// Emits after a node is added or deleted, on the thread that did it; not on a change of the current node.
    public var nodesUpdatedPublisher: AnyPublisher<Void, Never> {
        nodeManager.nodesUpdatedPublisher
            .filter { $0 == .zano }
            .map { _ in () }
            .eraseToAnyPublisher()
    }

    /// Makes a listed node current and recreates the wallets' adapters; a node not in `nodes()` is ignored.
    public func setCurrent(node: ZanoNode) {
        guard nodeManager.allNodes(blockchainType: .zano).contains(node) else {
            return
        }

        nodeManager.setCurrent(node: node, blockchainType: .zano)
    }

    /// Deletes one of the user's own nodes; any other node is ignored. Deleting the current node makes the first
    /// built-in node current and recreates the wallets' adapters.
    public func delete(node: ZanoNode) {
        guard nodes().customNodes.contains(node) else {
            return
        }

        nodeManager.delete(node: node, blockchainType: .zano)
    }

    /// Adds an own node by its URL; surrounding whitespace is ignored. A storage failure is not reported: the result is
    /// still `.added`, and the node does not appear in `nodes()`.
    public func add(urlString: String) -> ZanoNodeAddResult {
        let url: URL

        do {
            url = try ZanoNodeUrlValidator.validate(urlString: urlString)
        } catch {
            return .invalidUrl
        }

        guard !nodeManager.allNodes(blockchainType: .zano).contains(where: { $0.url == url }) else {
            return .exists
        }

        nodeManager.addNew(blockchainType: .zano, url: url)
        return .added
    }
}

public extension ZanoPlugin {
    /// The node selection. Requires a bootstrapped plugin.
    var nodeSettings: ZanoNodeSettingsService {
        ZanoNodeSettingsService(nodeManager: nodeManager)
    }
}
