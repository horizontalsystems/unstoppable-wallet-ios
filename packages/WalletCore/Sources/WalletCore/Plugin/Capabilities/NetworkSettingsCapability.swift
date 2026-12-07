import Combine
import MarketKit
import SwiftUI

/// A row the plugin adds to the Blockchain settings screen.
public struct NetworkSettingsItem {
    public let blockchainType: BlockchainType
    /// The current node or source name, shown as the row's subtitle.
    public let title: String
    /// Sent with page `.blockchainSettings` when the row is opened.
    public let openStatEvent: StatEvent?
    /// The screen the row opens.
    public let destination: (Blockchain, Binding<Bool>) -> AnyView
    /// Where the screen lists the row.
    public let placement: Placement

    public init(blockchainType: BlockchainType, title: String, openStatEvent: StatEvent?, placement: Placement = .standard, destination: @escaping (Blockchain, Binding<Bool>) -> AnyView) {
        self.blockchainType = blockchainType
        self.title = title
        self.openStatEvent = openStatEvent
        self.placement = placement
        self.destination = destination
    }
}

public extension NetworkSettingsItem {
    enum Placement {
        /// In the first section, with the Bitcoin-family and Zcash rows, sorted by blockchain order.
        case standard
        /// In the second section, which holds the built-in sync-source rows (the EVM chains, then Tron): after those rows,
        /// in the order the plugins return them.
        case afterSyncSources
    }
}

/// Supplies the node-network handlers and the Blockchain settings rows of the plugin's blockchains.
public protocol NetworkSettingsCapability: BlockchainPlugin {
    /// A constant: read before `bootstrap`, from an un-bootstrapped instance.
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
    func changeSourceDestination(wallet _: Wallet) -> ((Binding<Bool>) -> AnyView)? {
        nil
    }
}
