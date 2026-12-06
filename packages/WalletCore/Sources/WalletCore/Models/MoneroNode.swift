import Foundation
#if canImport(MoneroKit)
    import MoneroKit
#endif

class MoneroNode {
    let name: String
    let node: Node

    init(name: String, node: Node) {
        self.name = name
        self.node = node
    }
}

extension MoneroNode: Equatable {
    static func == (lhs: MoneroNode, rhs: MoneroNode) -> Bool {
        lhs.node.url == rhs.node.url && lhs.node.isTrusted == rhs.node.isTrusted
    }
}
