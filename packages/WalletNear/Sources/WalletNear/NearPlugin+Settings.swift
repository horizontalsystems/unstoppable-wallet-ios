import Combine
import WalletCore

extension NearPlugin: NetworkSettingsCapability {
    public var networkSettingsUpdated: AnyPublisher<Void, Never> {
        nodeManager.nodeUpdatedPublisher
            .map { _ in () }
            .eraseToAnyPublisher()
    }
}

public extension NearPlugin {
    /// The name of the node the NEAR kit connects to, the subtitle of the Blockchain settings row.
    var currentNodeName: String {
        nodeManager.node(network: kitManager.network).name
    }
}
