import SwiftUI

/// Supplies the Blockchain settings rows of a plugin's blockchains and the screen a sync error offers.
/// The screen refreshes its rows on the plugin's `NetworkSettingsCapability.networkSettingsUpdated`.
public protocol NetworkSettingsUI: ChainUI {
    /// The rows the Blockchain settings screen shows, placed by their `placement`: `.standard` rows in the first section,
    /// sorted by blockchain order, `.afterSyncSources` rows after the built-in sync-source rows in plugin order, each
    /// plugin's in the order it returns them.
    func networkSettingsItems() -> [NetworkSettingsItem]
    /// The screen the sync error sheet of the wallet offers to change its source; nil offers none.
    func changeSourceDestination(wallet: Wallet) -> ((Binding<Bool>) -> AnyView)?
}

public extension NetworkSettingsUI {
    func networkSettingsItems() -> [NetworkSettingsItem] {
        []
    }

    func changeSourceDestination(wallet _: Wallet) -> ((Binding<Bool>) -> AnyView)? {
        nil
    }
}
