import SwiftUI
import WalletCore
import WalletNear

/// The NEAR screens: the account picker a restored phrase opens with, and the node row of Blockchain settings.
final class NearUI: RestoreSettingsUI, NetworkSettingsUI {
    private let plugin: NearPlugin

    init(plugin: NearPlugin) {
        self.plugin = plugin
    }

    var pluginId: String {
        plugin.id
    }

    let restoreSettingsHandlers: [RestoreSettingsHandler.Type] = [NearAccountRestoreSettingsHandler.self]

    func networkSettingsItems() -> [NetworkSettingsItem] {
        [
            NetworkSettingsItem(
                blockchainType: .near,
                title: plugin.currentNodeName,
                openStatEvent: .openBlockchainSettingsNear,
                placement: .afterSyncSources,
                destination: { blockchain, isPresented in
                    AnyView(NodeNetworkView(blockchain: blockchain, isPresented: isPresented, stats: Self.nodeNetworkStats))
                }
            ),
        ]
    }

    /// The node screen's events: sent on a saved node choice only. NEAR has no custom nodes.
    private static let nodeNetworkStats = NodeNetworkStats(page: .blockchainSettingsNear, switchNode: { _ in .switchNearNode })
}
