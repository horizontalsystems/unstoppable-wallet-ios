import EvmKit
import Foundation

public class EvmSyncSource: Identifiable {
    let name: String
    public let rpcSource: RpcSource
    public let transactionSource: EvmKit.TransactionSource

    init(name: String, rpcSource: RpcSource, transactionSource: EvmKit.TransactionSource) {
        self.name = name
        self.rpcSource = rpcSource
        self.transactionSource = transactionSource
    }

    public var id: URL {
        rpcSource.url
    }

    var isHttp: Bool {
        rpcSource.nodes != nil
    }

    /// One node per URL of an HTTP source, each with this source's own credentials and marked as user-added or
    /// predefined so the kit knows how far to trust their replies; none for a websocket source.
    func rpcNodes(isUserAdded: Bool) -> [RpcNode] {
        (rpcSource.nodes ?? []).map { RpcNode(url: $0.url, auth: $0.auth, headers: $0.headers, isUserAdded: isUserAdded) }
    }
}

extension EvmSyncSource: Equatable {
    public static func == (lhs: EvmSyncSource, rhs: EvmSyncSource) -> Bool {
        lhs.rpcSource.url == rhs.rpcSource.url
    }
}

extension RpcSource {
    var url: URL {
        switch self {
        case let .webSocket(url, _): return url
        case let .httpPool(nodes): return nodes[0].url
        }
    }
}
