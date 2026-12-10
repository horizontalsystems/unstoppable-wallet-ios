import Combine
import MarketKit
import SwiftUI

/// Supplies the node-network handlers and the Blockchain settings rows of the plugin's blockchains.
public protocol NetworkSettingsCapability: BlockchainPlugin {
    /// A constant: must not depend on `bootstrap`, since it may be read from an un-bootstrapped instance (tests);
    /// `Core.init` reads it once, on the main thread, after `bootstrap`.
    var nodeNetworkHandlers: [NodeNetworkHandlerProvider.Type] { get }
    /// Called on the main thread.
    func networkSettingsItems() -> [NetworkSettingsItem]
    /// May emit on any thread; the consumer hops to main.
    var networkSettingsUpdated: AnyPublisher<Void, Never> { get }
    /// The screen the sync error sheet of the wallet offers to change its source; nil offers none.
    /// Called on the main thread.
    func changeSourceDestination(wallet: Wallet) -> ((Binding<Bool>) -> AnyView)?
}

public extension NetworkSettingsCapability {
    /// None: the rows come from the plugin's `NetworkSettingsUI`.
    func networkSettingsItems() -> [NetworkSettingsItem] {
        []
    }

    func changeSourceDestination(wallet _: Wallet) -> ((Binding<Bool>) -> AnyView)? {
        nil
    }
}
