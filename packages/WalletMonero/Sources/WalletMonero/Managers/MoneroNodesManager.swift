import Combine
import Foundation
import MarketKit
import MoneroKit
import WalletCore

class MoneroNodeManager {
    private let blockchainSettingsStorage: BlockchainSettingsStorage
    private let moneroNodeStorage: MoneroNodeStorage

    private static let keyNode = "monero-node"
    private static let keyAutoSelect = "monero-auto-select"

    private let nodeSubject = PassthroughSubject<BlockchainType, Never>()
    private let nodesUpdatedSubject = PassthroughSubject<BlockchainType, Never>()

    // Set at construction time: while true the Monero adapter is not created, so the wallet
    // never connects to a stale stored node before the fastest one is resolved on startup.
    // Lock-protected: written from the startup Task, read from the adapter queue.
    private let resolvingLock = NSLock()
    private var _isResolvingFastestNode = false

    var isResolvingFastestNode: Bool {
        resolvingLock.withLock { _isResolvingFastestNode }
    }

    /// Nodes lagging more than this many blocks behind the best-known tip are never
    /// auto-selected, no matter how fast they respond.
    private static let heightLagThreshold: UInt64 = 10
    /// Only switch away from a working current node when the winner is meaningfully faster,
    /// so repeated pings don't flip-flop nodes (and tear down the wallet) over noise.
    private static let switchLatencyGain: TimeInterval = 0.1

    // Mirrors NodePinger.probeUrl's scheme inference: an explicit scheme wins; a bare
    // "host:port" URL is TLS only when the port implies it (443/18443).
    static func isTls(url: URL) -> Bool {
        let raw = url.absoluteString
        if raw.hasPrefix("https://") {
            return true
        }
        if raw.hasPrefix("http://") {
            return false
        }

        let port = URLComponents(string: "http://\(raw)")?.port
        return port == 443 || port == 18443
    }

    init(blockchainSettingsStorage: BlockchainSettingsStorage, moneroNodeStorage: MoneroNodeStorage) {
        self.blockchainSettingsStorage = blockchainSettingsStorage
        self.moneroNodeStorage = moneroNodeStorage

        _isResolvingFastestNode = Self.autoSelectEnabled(blockchainSettingsStorage: blockchainSettingsStorage)
    }

    private func saveCurrent(nodeUrl: URL, blockchainType: BlockchainType) {
        blockchainSettingsStorage.save(value: nodeUrl.absoluteString, blockchainType: blockchainType, key: Self.keyNode)
        nodeSubject.send(blockchainType)
    }

    private func saveNode(blockchainType: BlockchainType, url: URL, isTrusted: Bool, login: String? = nil, password: String? = nil) {
        let defaultNodes = defaultNodes(blockchainType: blockchainType)
        if let defaultNode = defaultNodes.first(where: { $0.node.url.absoluteString == url.absoluteString }),
           defaultNode.node.isTrusted == isTrusted, defaultNode.node.login == login, defaultNode.node.password == password
        {
            try? moneroNodeStorage.delete(blockchainTypeUid: blockchainType.uid, url: url.absoluteString)
        } else {
            let record = MoneroNodeRecord(
                blockchainTypeUid: blockchainType.uid,
                url: url.absoluteString,
                isTrusted: isTrusted,
                login: login,
                password: password
            )

            try? moneroNodeStorage.save(record: record)
        }

        nodesUpdatedSubject.send(blockchainType)
    }

    /// NOTE: NodePinger reaches these over URLSession, so every plain-HTTP host here needs a
    /// matching NSExceptionDomains entry in the app's Info.plist (the C++ wallet's own sockets
    /// are not subject to ATS). A node missing there syncs fine but always pings "Unreachable".
    /// Plain-HTTP nodes are manual-only: auto-select considers TLS endpoints exclusively
    /// (see fastestNode), so prefer an explicit https:// URL whenever a node supports it.
    private func defaultNodes(blockchainType: BlockchainType) -> [MoneroNode] {
        switch blockchainType {
        case .monero:
            return [
                MoneroNode(
                    name: "unstoppable.money",
                    node: .init(url: URL(string: "https://xmr.unstoppable.money")!, isTrusted: true)
                ),
                MoneroNode(
                    name: "xmr.rocks",
                    node: .init(url: URL(string: "node.xmr.rocks:18089")!, isTrusted: false)
                ),
                MoneroNode(
                    name: "sethforprivacy.com",
                    node: .init(url: URL(string: "node.sethforprivacy.com:18089")!, isTrusted: false)
                ),
                MoneroNode(
                    name: "monerodevs.org",
                    node: .init(url: URL(string: "node.monerodevs.org:18089")!, isTrusted: false)
                ),
                MoneroNode(
                    name: "monerujo.io",
                    node: .init(url: URL(string: "nodex.monerujo.io:18081")!, isTrusted: false)
                ),
                MoneroNode(
                    name: "cakewallet.com",
                    node: .init(url: URL(string: "https://xmr-node.cakewallet.com:18081")!, isTrusted: false)
                ),
                MoneroNode(
                    name: "stackwallet.com",
                    node: .init(url: URL(string: "monero.stackwallet.com:18081")!, isTrusted: false)
                ),
                MoneroNode(
                    name: "hashvault.pro",
                    node: .init(url: URL(string: "nodes.hashvault.pro:18081")!, isTrusted: false)
                ),
                MoneroNode(
                    name: "xmr-tw.org",
                    node: .init(url: URL(string: "opennode.xmr-tw.org:18089/mainnet/xmr-tw.org")!, isTrusted: false)
                ),
            ]
        default:
            return []
        }
    }
}

extension MoneroNodeManager {
    var autoSelectEnabled: Bool {
        get { Self.autoSelectEnabled(blockchainSettingsStorage: blockchainSettingsStorage) }
        set { blockchainSettingsStorage.save(value: newValue ? "true" : "false", blockchainType: .monero, key: Self.keyAutoSelect) }
    }

    private static func autoSelectEnabled(blockchainSettingsStorage: BlockchainSettingsStorage) -> Bool {
        blockchainSettingsStorage.value(blockchainType: .monero, key: keyAutoSelect).map { $0 == "true" } ?? false
    }

    func pingNodes(blockchainType: BlockchainType) async -> [NodePingResult] {
        await NodePinger.ping(nodes: allNodes(blockchainType: blockchainType).map(\.node))
    }

    /// Picks the fastest of the valid, reachable TLS nodes that are not lagging behind the
    /// best-known chain tip. Plain-HTTP nodes are never auto-selected — silently switching
    /// a user onto plaintext RPC traffic would downgrade their privacy; they stay available
    /// for explicit manual selection only. Returns nil when the current node should be kept
    /// (hysteresis) or no candidate qualifies.
    func fastestNode(results: [NodePingResult], blockchainType: BlockchainType) -> MoneroNode? {
        let candidates = results.filter { $0.isValid && $0.responseTime != nil && Self.isTls(url: $0.node.url) }

        guard let maxHeight = candidates.map(\.height).max() else { return nil }

        // Subtraction, not `height + threshold >= maxHeight`: a node reporting a height near
        // UInt64.max would trap the addition. maxHeight is the candidate maximum, so the
        // difference can never underflow.
        let fresh = candidates.filter { maxHeight - $0.height <= Self.heightLagThreshold }

        guard let fastest = fresh.min(by: { ($0.responseTime ?? .infinity) < ($1.responseTime ?? .infinity) }) else { return nil }

        let current = node(blockchainType: blockchainType)

        guard fastest.node.url != current.node.url else { return nil }

        if let currentResult = fresh.first(where: { $0.node.url == current.node.url }),
           let currentTime = currentResult.responseTime,
           let fastestTime = fastest.responseTime,
           currentTime <= fastestTime + Self.switchLatencyGain
        {
            return nil
        }

        return allNodes(blockchainType: blockchainType).first { $0.node.url == fastest.node.url }
    }

    /// Startup path: persists the winner WITHOUT firing nodeSubject - the Monero adapter was
    /// deferred while this ran, so there is nothing to tear down; the adapter is then created
    /// once, already pointing at the fastest node.
    func autoSelectFastestNodeOnStartup() async {
        defer { resolvingLock.withLock { _isResolvingFastestNode = false } }

        guard autoSelectEnabled else { return }

        let results = await pingNodes(blockchainType: .monero)

        guard let fastest = fastestNode(results: results, blockchainType: .monero) else { return }

        blockchainSettingsStorage.save(value: fastest.node.url.absoluteString, blockchainType: .monero, key: Self.keyNode)
    }

    var nodePublisher: AnyPublisher<BlockchainType, Never> {
        nodeSubject.eraseToAnyPublisher()
    }

    /// Emits after a node is added, deleted or made current, on the thread that did it; adding a node emits twice.
    var nodesUpdatedPublisher: AnyPublisher<BlockchainType, Never> {
        nodesUpdatedSubject.eraseToAnyPublisher()
    }

    func customNodes(blockchainType: BlockchainType?) -> [MoneroNode] {
        do {
            let records: [MoneroNodeRecord]
            if let blockchainType {
                records = try moneroNodeStorage.records(blockchainTypeUid: blockchainType.uid)
            } else {
                records = try moneroNodeStorage.getAll()
            }

            return records.compactMap { record in
                guard let url = URL(string: record.url) else {
                    return nil
                }

                return MoneroNode(
                    name: url.host ?? "",
                    node: .init(url: url, isTrusted: record.isTrusted, login: record.login, password: record.password)
                )
            }
        } catch {
            return []
        }
    }

    func defaultAndCustomNodes(blockchainType: BlockchainType) -> ([MoneroNode], [MoneroNode]) {
        var defaultNodes = defaultNodes(blockchainType: blockchainType)
        var customNodes = customNodes(blockchainType: blockchainType)

        for (index, defaultNode) in defaultNodes.enumerated() {
            if let customNodeIndex = customNodes.firstIndex(where: { $0.node.url.absoluteString == defaultNode.node.url.absoluteString }) {
                let customNode = customNodes[customNodeIndex]

                defaultNodes[index] = MoneroNode(
                    name: defaultNode.name,
                    node: .init(
                        url: defaultNode.node.url,
                        isTrusted: customNode.node.isTrusted,
                        login: customNode.node.login,
                        password: customNode.node.password
                    )
                )

                customNodes.remove(at: customNodeIndex)
            }
        }

        return (defaultNodes, customNodes)
    }

    func allNodes(blockchainType: BlockchainType) -> [MoneroNode] {
        let (defaultNodes, customNodes) = defaultAndCustomNodes(blockchainType: blockchainType)
        return defaultNodes + customNodes
    }

    func node(blockchainType: BlockchainType) -> MoneroNode {
        let nodes = allNodes(blockchainType: blockchainType)

        if let urlString = blockchainSettingsStorage.value(blockchainType: blockchainType, key: Self.keyNode),
           let node = nodes.first(where: { $0.node.url.absoluteString == urlString })
        {
            return node
        }

        return nodes[0]
    }

    func setCurrent(node: MoneroNode, blockchainType: BlockchainType) {
        saveNode(blockchainType: blockchainType, url: node.node.url, isTrusted: node.node.isTrusted)
        saveCurrent(nodeUrl: node.node.url, blockchainType: blockchainType)
    }

    func addNew(blockchainType: BlockchainType, url: URL, isTrusted: Bool, login: String? = nil, password: String? = nil) {
        saveNode(blockchainType: blockchainType, url: url, isTrusted: isTrusted, login: login, password: password)

        if let node = customNodes(blockchainType: blockchainType).first(where: { $0.node.url == url }) {
            saveCurrent(nodeUrl: node.node.url, blockchainType: blockchainType)
        }

        nodesUpdatedSubject.send(blockchainType)
    }

    func delete(node: MoneroNode, blockchainType: BlockchainType) {
        let isCurrent = self.node(blockchainType: blockchainType) == node

        try? moneroNodeStorage.delete(blockchainTypeUid: blockchainType.uid, url: node.node.url.absoluteString)

        if isCurrent {
            nodeSubject.send(blockchainType)
        }

        nodesUpdatedSubject.send(blockchainType)
    }
}

extension MoneroNodeManager {
    var customNodeRecords: [MoneroNodeRecord] {
        (try? moneroNodeStorage.getAll()) ?? []
    }

    var selectedNodes: [SelectedNode] {
        let type = BlockchainType.monero
        return [
            SelectedNode(
                blockchainTypeUid: type.uid,
                url: node(blockchainType: type).node.url.absoluteString
            ),
        ]
    }
}

extension MoneroNodeManager {
    func decrypt(nodes: [CustomNode], crypto backupCrypto: BackupSectionCrypto) throws -> [MoneroNodeRecord] {
        try nodes.map { node in
            let password = try node.password
                .flatMap { try backupCrypto.decrypt(crypto: $0) }
                .flatMap { String(data: $0, encoding: .utf8) }

            return MoneroNodeRecord(
                blockchainTypeUid: node.blockchainTypeUid,
                url: node.url,
                isTrusted: node.isTrusted,
                login: node.login,
                password: password
            )
        }
    }

    func encrypt(nodes: [MoneroNodeRecord], crypto backupCrypto: BackupSectionCrypto) throws -> [CustomNode] {
        try nodes.map { node in
            let crypto = try node.password
                .flatMap { $0.isEmpty ? nil : $0 }
                .flatMap { $0.data(using: .utf8) }
                .flatMap { try backupCrypto.encrypt(data: $0) }

            return CustomNode(
                blockchainTypeUid: node.blockchainTypeUid,
                url: node.url,
                isTrusted: node.isTrusted,
                login: node.login,
                password: crypto
            )
        }
    }
}

extension MoneroNodeManager {
    func restore(selected: [SelectedNode], custom: [MoneroNodeRecord]) {
        var blockchainTypes = Set<BlockchainType>()
        for node in custom {
            blockchainTypes.insert(BlockchainType(uid: node.blockchainTypeUid))
            try? moneroNodeStorage.save(record: node)
        }

        for node in selected {
            let blockchainType = BlockchainType(uid: node.blockchainTypeUid)
            if let moneroNode = allNodes(blockchainType: blockchainType)
                .first(where: { $0.node.url.absoluteString == node.url })
            {
                saveCurrent(nodeUrl: moneroNode.node.url, blockchainType: blockchainType)
            }
        }

        for blockchainType in blockchainTypes {
            nodeSubject.send(blockchainType)
        }
    }
}

extension MoneroNodeManager {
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
        let isTrusted: Bool
        let login: String?
        let password: BackupCrypto?

        enum CodingKeys: String, CodingKey {
            case blockchainTypeUid = "blockchain_type_id"
            case url
            case isTrusted
            case login
            case password
        }
    }

    struct NodeBackup: Codable {
        let selected: [SelectedNode]
        let custom: [CustomNode]
    }

    /// A custom node of the plain section: its password as text.
    struct PlainCustomNode: Codable {
        let blockchainTypeUid: String
        let url: String
        let isTrusted: Bool
        let login: String?
        let password: String?

        enum CodingKeys: String, CodingKey {
            case blockchainTypeUid = "blockchain_type_id"
            case url
            case isTrusted
            case login
            case password
        }

        init(record: MoneroNodeRecord) {
            blockchainTypeUid = record.blockchainTypeUid
            url = record.url
            isTrusted = record.isTrusted
            login = record.login
            password = record.password
        }

        var record: MoneroNodeRecord {
            MoneroNodeRecord(blockchainTypeUid: blockchainTypeUid, url: url, isTrusted: isTrusted, login: login, password: password)
        }
    }

    /// The plain section, which the app holds between reading a backup file and restoring it.
    struct PlainNodeBackup: Codable {
        let selected: [SelectedNode]
        let custom: [PlainCustomNode]
    }
}
