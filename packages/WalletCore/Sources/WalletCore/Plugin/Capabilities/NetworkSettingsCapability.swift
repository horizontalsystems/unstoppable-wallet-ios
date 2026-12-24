import Combine

/// Supplies the node-network handlers of the plugin's blockchains and tells when their settings change; the Blockchain
/// settings rows come from the host's `NetworkSettingsUI`.
public protocol NetworkSettingsCapability: BlockchainPlugin {
    /// A constant: must not depend on `bootstrap`, since it may be read from an un-bootstrapped instance (tests);
    /// `Core.init` reads it once, on the main thread, after `bootstrap`.
    var nodeNetworkHandlers: [NodeNetworkHandlerProvider.Type] { get }
    /// May emit on any thread; the consumer hops to main.
    var networkSettingsUpdated: AnyPublisher<Void, Never> { get }
}
