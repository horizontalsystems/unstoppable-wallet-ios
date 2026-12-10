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
