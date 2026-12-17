import MarketKit
import SwiftUI
import WalletCore
import WalletXrp

/// The XRP screens: the receive screen with the trust line activation, the native XRP token page with the reserve, and
/// the node row of Blockchain settings.
final class XrpUI: ReceiveUI, TokenPageUI, NetworkSettingsUI {
    private let plugin: XrpPlugin

    init(plugin: XrpPlugin) {
        self.plugin = plugin
    }

    var pluginId: String {
        plugin.id
    }

    func receiveAddressView(wallet: Wallet, path _: Binding<NavigationPath>, onDismiss: (() -> Void)?) -> AnyView? {
        guard wallet.token.blockchainType == .xrp else {
            return nil
        }

        return AnyView(XrpReceiveAddressView(wallet: wallet, onDismiss: onDismiss))
    }

    /// The native XRP page shows the reserve; an issued token has the generic page.
    func tokenPageView(wallet: Wallet, adapter: IAdapter) -> AnyView? {
        guard let service = XrpTokenPageService(adapter: adapter) else {
            return nil
        }

        return AnyView(XrpWalletTokenView(wallet: wallet, service: service))
    }

    func networkSettingsItems() -> [NetworkSettingsItem] {
        [
            NetworkSettingsItem(
                blockchainType: .xrp,
                title: plugin.currentNodeName,
                openStatEvent: .openBlockchainSettingsXrp,
                placement: .afterSyncSources,
                destination: { blockchain, isPresented in
                    AnyView(NodeNetworkView(blockchain: blockchain, isPresented: isPresented, stats: Self.nodeNetworkStats))
                }
            ),
        ]
    }

    /// The node screen's events: sent on a saved node choice only. XRP has no custom nodes.
    private static let nodeNetworkStats = NodeNetworkStats(page: .blockchainSettingsXrp, switchNode: { _ in .switchXrpNode })
}
