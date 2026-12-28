import MarketKit
import SwiftUI
import WalletCore
import WalletThorChain

/// The THORChain and Maya endpoint screens (the Blockchain settings rows and the screen the sync error sheet offers), and
/// the RUNE token page with the way into bonding.
final class ThorChainUI: NetworkSettingsUI, TokenPageUI {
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
            items.append(item(endpointSelection: thorChainSelection, title: title(endpointSelection: thorChainSelection, familyId: familyId)))
        }

        let mayaChainSelection = plugin.endpointSelection(blockchainType: .mayaChain)
        if mayaChainSelection.hasChoice, let familyId = mayaChainSelection.currentFamilyId() {
            items.append(item(endpointSelection: mayaChainSelection, title: title(endpointSelection: mayaChainSelection, familyId: familyId)))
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

    /// The page of RUNE on THORChain; Maya and the other THORChain tokens are not bonded and have the generic one.
    func tokenPageView(wallet: Wallet, adapter: IAdapter) -> AnyView? {
        guard let service = plugin.bondService(wallet: wallet, adapter: adapter) else {
            return nil
        }

        return AnyView(ThorChainWalletTokenView(wallet: wallet, service: service))
    }

    /// "Auto" in Auto-Select mode, else the family in use.
    private func title(endpointSelection: ThorChainEndpointSelection, familyId: String) -> String {
        endpointSelection.autoSelectEnabled() ? "evm_network.auto".localized : familyId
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
