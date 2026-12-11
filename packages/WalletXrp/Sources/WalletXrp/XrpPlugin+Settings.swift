import Combine
import WalletCore

extension XrpPlugin: NetworkSettingsCapability {
    public var networkSettingsUpdated: AnyPublisher<Void, Never> {
        nodeManager.nodeUpdatedPublisher
            .map { _ in () }
            .eraseToAnyPublisher()
    }
}

public extension XrpPlugin {
    /// The name of the node the XRP kit connects to, the subtitle of the Blockchain settings row.
    var currentNodeName: String {
        nodeManager.node(network: kitManager.network).name
    }
}
