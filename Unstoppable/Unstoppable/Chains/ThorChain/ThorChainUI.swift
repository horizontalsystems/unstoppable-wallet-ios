import MarketKit
import SwiftUI
import WalletCore
import WalletThorChain

/// The THORChain and Maya endpoint screens: the Blockchain settings rows and the screen the sync error sheet offers.
final class ThorChainUI: NetworkSettingsUI {
    private let plugin: ThorChainPlugin

    init(plugin: ThorChainPlugin) {
        self.plugin = plugin
    }

    var pluginId: String {
        plugin.id
    }

    /// The THORChain row, and the Maya row once Maya has a second endpoint family: a single family leaves nothing to
    /// select. Both are listed after the built-in sync-source rows (`.afterSyncSources`).
    func networkSettingsItems() -> [NetworkSettingsItem] {
        var items = [NetworkSettingsItem]()

        let thorChainSelection = plugin.endpointSelection(blockchainType: .thorChain)
        if let familyId = thorChainSelection.currentFamilyId() {
            items.append(item(endpointSelection: thorChainSelection, title: familyId))
        }

        let mayaChainSelection = plugin.endpointSelection(blockchainType: .mayaChain)
        if mayaChainSelection.hasChoice, let familyId = mayaChainSelection.currentFamilyId() {
            items.append(item(endpointSelection: mayaChainSelection, title: familyId))
        }

        return items
    }

    /// A THORChain or Maya wallet that does not sync offers the endpoint selection of its network only when that network
    /// has more than one endpoint family. One family or none, or families that cannot be read, leave nothing to select,
    /// and the result is nil.
    func changeSourceDestination(wallet: Wallet) -> ((Binding<Bool>) -> AnyView)? {
        let blockchainType = wallet.token.blockchainType
        guard blockchainType == .thorChain || blockchainType == .mayaChain else {
            return nil
        }

        let endpointSelection = plugin.endpointSelection(blockchainType: blockchainType)
        guard endpointSelection.hasChoice else {
            return nil
        }

        let blockchain = wallet.token.blockchain

        return { isPresented in
            AnyView(ThorChainNetworkView(blockchain: blockchain, endpointSelection: endpointSelection, isPresented: isPresented))
        }
    }

    private func item(endpointSelection: ThorChainEndpointSelection, title: String) -> NetworkSettingsItem {
        NetworkSettingsItem(
            blockchainType: endpointSelection.blockchainType,
            title: title,
            openStatEvent: nil,
            placement: .afterSyncSources,
            destination: { blockchain, isPresented in
                AnyView(ThorChainNetworkView(blockchain: blockchain, endpointSelection: endpointSelection, isPresented: isPresented))
            }
        )
    }
}
