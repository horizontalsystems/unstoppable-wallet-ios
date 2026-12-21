import MarketKit
import SwiftUI
import WalletCore
import WalletZano

/// The Zano screens: the token page with the birthday height, and the node screen opened from Blockchain settings and
/// the sync error sheet.
final class ZanoUI: TokenPageUI, NetworkSettingsUI {
    private let plugin: ZanoPlugin

    /// Stores the plugin only: it is bootstrapped later, and every service it gives requires that.
    init(plugin: ZanoPlugin) {
        self.plugin = plugin
    }

    var pluginId: String {
        plugin.id
    }

    /// Every Zano wallet, ZANO and its assets, has the Zano page.
    func tokenPageView(wallet: Wallet, adapter: IAdapter) -> AnyView? {
        guard let service = plugin.tokenPageService(wallet: wallet, adapter: adapter),
              let provider = plugin.birthdayInputProvider(blockchainType: .zano)
        else {
            return nil
        }

        return AnyView(ZanoWalletTokenView(wallet: wallet, service: service, birthdayInputProvider: provider))
    }

    func networkSettingsItems() -> [NetworkSettingsItem] {
        let service = plugin.nodeSettings

        return [
            NetworkSettingsItem(
                blockchainType: .zano,
                title: service.currentNode.name,
                openStatEvent: .openBlockchainSettingsZano,
                destination: { blockchain, isPresented in
                    AnyView(ZanoNetworkView(blockchain: blockchain, service: service, isPresented: isPresented))
                }
            ),
        ]
    }

    /// A Zano wallet that does not sync offers the node selection.
    func changeSourceDestination(wallet: Wallet) -> ((Binding<Bool>) -> AnyView)? {
        guard wallet.token.blockchainType == .zano else {
            return nil
        }

        let blockchain = wallet.token.blockchain
        let service = plugin.nodeSettings

        return { isPresented in
            AnyView(ZanoNetworkView(blockchain: blockchain, service: service, isPresented: isPresented))
        }
    }
}
