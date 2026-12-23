import Foundation
import WalletCore

/// The outcome of adding a node by its URL.
public enum ZcashNodeAddResult: Sendable {
    /// The node is stored and the node list publisher fired; it does not become current.
    case added
    /// The text is not an http or https URL with a host and a valid port, and nothing else.
    case invalidUrl
    /// A built-in or own node already has this URL.
    case exists
    /// The node could not be stored. The text is the error's description.
    case failed(String)
}

/// The Zcash node row of Blockchain settings and the add-node screen. Meant for the main thread; it is not `Sendable`.
/// Stateless: every access to `ZcashPlugin.nodeSettings` gives a new instance.
public final class ZcashNodeSettingsService {
    private let nodeManager: ZcashNodeManager

    init(nodeManager: ZcashNodeManager) {
        self.nodeManager = nodeManager
    }

    /// The name of the node Zcash wallets sync with.
    public var currentNodeName: String {
        nodeManager.node(blockchainType: .zcash).name
    }

    /// Adds an own node by its URL; surrounding whitespace is ignored and a URL without a scheme gets `https://`. The
    /// port defaults to 443. The node is stored and the node list publisher fires; it does not become current.
    public func add(urlString: String) -> ZcashNodeAddResult {
        var urlString = urlString.trimmingCharacters(in: .whitespacesAndNewlines)

        if !urlString.isEmpty, !urlString.contains("://") {
            urlString = "https://" + urlString
        }

        guard let parsed = URLComponents(string: urlString),
              let scheme = parsed.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parsed.host?.lowercased(), !host.isEmpty,
              parsed.user == nil, parsed.password == nil,
              parsed.path.isEmpty || parsed.path == "/",
              parsed.query == nil, parsed.fragment == nil
        else {
            return .invalidUrl
        }

        let port = parsed.port ?? 443
        guard (1 ... 65535).contains(port) else {
            return .invalidUrl
        }

        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.port = port

        guard let url = components.url else {
            return .invalidUrl
        }

        guard !nodeManager.allNodes(blockchainType: .zcash).contains(where: { $0.url == url }) else {
            return .exists
        }

        do {
            try nodeManager.addNew(blockchainType: .zcash, url: url)
            return .added
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}

public extension ZcashPlugin {
    /// The node row and the add-node screen. Requires a bootstrapped plugin.
    var nodeSettings: ZcashNodeSettingsService {
        ZcashNodeSettingsService(nodeManager: nodeManager)
    }
}
