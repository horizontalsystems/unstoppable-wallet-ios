import Combine
import Foundation
import MoneroKit
import WalletCore

/// A node a Monero wallet can sync with. `isTrusted` is the stored trust flag of the node.
public struct MoneroNodeItem: Identifiable, Equatable, Sendable {
    public let name: String
    public let url: URL
    public let isTrusted: Bool

    public var id: String {
        url.absoluteString
    }

    init(name: String, url: URL, isTrusted: Bool) {
        self.name = name
        self.url = url
        self.isTrusted = isTrusted
    }

    init(node: MoneroNode) {
        self.init(name: node.name, url: node.node.url, isTrusted: node.node.isTrusted)
    }
}

/// The answer of one node to a ping.
public struct MoneroNodePing: Equatable, Sendable {
    public enum Speed: Sendable {
        case good, medium, slow
    }

    public enum Status: Equatable, Sendable {
        /// No answer within the timeout, or an answer that is not a plausible Monero node.
        case unreachable
        case reachable(milliseconds: Int, speed: Speed)
    }

    public let url: URL
    public let status: Status

    init(url: URL, status: Status) {
        self.url = url
        self.status = status
    }

    init(result: NodePingResult) {
        let status: Status

        if let responseTime = result.responseTime, result.isValid {
            let speed: Speed
            if responseTime <= NodePingResult.pingGood {
                speed = .good
            } else if responseTime <= NodePingResult.pingMedium {
                speed = .medium
            } else {
                speed = .slow
            }

            status = .reachable(milliseconds: Int(responseTime * 1000), speed: speed)
        } else {
            status = .unreachable
        }

        self.init(url: result.node.url, status: status)
    }
}

/// One round of pings. The host shows `pings`; `MoneroNodeSettingsService.applyFastest(report:)` reads the rest.
///
/// `@unchecked Sendable`: `NodePingResult` is an immutable struct of value types (URL, Bool, String?, TimeInterval?,
/// UInt64, Int) that the kit does not declare `Sendable`.
public struct MoneroNodePingReport: @unchecked Sendable {
    public let pings: [MoneroNodePing]
    let results: [NodePingResult]

    init(results: [NodePingResult]) {
        self.results = results
        pings = results.map { MoneroNodePing(result: $0) }
    }
}

/// The outcome of adding a node by its URL.
public enum MoneroNodeAddResult: Sendable {
    /// The URL passed the checks and was handed to storage; a storage failure is not reported.
    case added
    /// The text is not an https URL with a host.
    case invalidUrl
    /// The https URL has no port.
    case portRequired
    /// A built-in or own node already has this host and port.
    case exists
}

/// The Monero node selection, for the host's node screen and its Blockchain settings row. Meant for the main thread;
/// `ping()` may be called from any task. Not `Sendable`. `nodesUpdatedPublisher` emits on the thread that made the
/// change, so subscribers hop to main. Stateless: every access to `MoneroPlugin.nodeSettings` gives a new instance.
public final class MoneroNodeSettingsService {
    private let nodeManager: MoneroNodeManager

    init(nodeManager: MoneroNodeManager) {
        self.nodeManager = nodeManager
    }

    /// The built-in nodes and the user's own. A built-in node whose trust the user changed stays in the first list,
    /// with the stored flag.
    public func nodes() -> (defaultNodes: [MoneroNodeItem], customNodes: [MoneroNodeItem]) {
        let (defaultNodes, customNodes) = nodeManager.defaultAndCustomNodes(blockchainType: .monero)
        return (defaultNodes.map { MoneroNodeItem(node: $0) }, customNodes.map { MoneroNodeItem(node: $0) })
    }

    /// The node the Monero kit connects to.
    public var currentNode: MoneroNodeItem {
        MoneroNodeItem(node: nodeManager.node(blockchainType: .monero))
    }

    /// The stored auto-select setting.
    public var autoSelectEnabled: Bool {
        nodeManager.autoSelectEnabled
    }

    /// Stores the auto-select setting. Saving it applies nothing by itself: the caller applies the fastest node.
    public func set(autoSelectEnabled: Bool) {
        nodeManager.autoSelectEnabled = autoSelectEnabled
    }

    /// Emits after a node is added, deleted or made current (also after `setCurrent`), on the thread that made the
    /// change.
    public var nodesUpdatedPublisher: AnyPublisher<Void, Never> {
        nodeManager.nodesUpdatedPublisher
            .filter { $0 == .monero }
            .map { _ in () }
            .eraseToAnyPublisher()
    }

    /// Pings every listed node, up to five seconds per node, all at once. May be called from any task; not
    /// cancellable.
    public func ping() async -> MoneroNodePingReport {
        await MoneroNodePingReport(results: nodeManager.pingNodes(blockchainType: .monero))
    }

    /// Makes the fastest qualifying node of `report` current, with the manager's height-lag and hysteresis rules.
    /// Returns the node made current; nil when the current one is kept (none qualifies, or it is not meaningfully
    /// slower). A switch recreates the wallets' adapters.
    @discardableResult public func applyFastest(report: MoneroNodePingReport) -> MoneroNodeItem? {
        guard !report.results.isEmpty, let fastest = nodeManager.fastestNode(results: report.results, blockchainType: .monero) else {
            return nil
        }

        nodeManager.setCurrent(node: fastest, blockchainType: .monero)
        return MoneroNodeItem(node: fastest)
    }

    /// Stores the trust flag of a listed node, makes it current and recreates the wallets' adapters. A node not in
    /// `nodes()` is ignored; storage failures are not reported.
    public func setCurrent(node: MoneroNodeItem, isTrusted: Bool) {
        guard let found = nodeManager.allNodes(blockchainType: .monero).first(where: { $0.node.url == node.url }) else {
            return
        }

        let updated = MoneroNode(
            name: found.name,
            node: Node(url: found.node.url, isTrusted: isTrusted, login: found.node.login, password: found.node.password)
        )

        nodeManager.setCurrent(node: updated, blockchainType: .monero)
    }

    /// Deletes one of the user's own nodes; any other node is ignored. Deleting the current node makes the first
    /// built-in node current and recreates the wallets' adapters.
    public func delete(node: MoneroNodeItem) {
        guard let found = nodeManager.defaultAndCustomNodes(blockchainType: .monero).1.first(where: { $0.node.url == node.url }) else {
            return
        }

        nodeManager.delete(node: found, blockchainType: .monero)
    }

    /// Adds an own node by its URL, with optional credentials; surrounding whitespace is ignored and empty credentials
    /// are dropped. The node is added as trusted and becomes current at once (the wallets' adapters are recreated). A
    /// storage failure is not reported and still returns `.added`.
    public func add(urlString: String, login: String, password: String) -> MoneroNodeAddResult {
        let url: URL

        do {
            url = try MoneroNodeUrlValidator.validate(urlString: urlString)
        } catch MoneroNodeUrlValidator.ValidationError.portRequired {
            return .portRequired
        } catch {
            return .invalidUrl
        }

        guard let canonical = MoneroNodeUrlValidator.canonical(url: url) else {
            return .invalidUrl
        }

        guard !nodeManager.allNodes(blockchainType: .monero).contains(where: { MoneroNodeUrlValidator.canonical(url: $0.node.url) == canonical }) else {
            return .exists
        }

        let trimmedLogin = login.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPassword = password.trimmingCharacters(in: .whitespacesAndNewlines)

        nodeManager.addNew(
            blockchainType: .monero,
            url: url,
            isTrusted: true,
            login: trimmedLogin.isEmpty ? nil : trimmedLogin,
            password: trimmedPassword.isEmpty ? nil : trimmedPassword
        )

        return .added
    }
}

public extension MoneroPlugin {
    /// The node selection. Requires a bootstrapped plugin.
    var nodeSettings: MoneroNodeSettingsService {
        MoneroNodeSettingsService(nodeManager: nodeManager)
    }
}
