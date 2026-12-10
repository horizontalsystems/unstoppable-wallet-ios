import SwiftUI

/// Supplies the Blockchain settings rows of a plugin's blockchains and the screen a sync error offers.
/// The screen refreshes its rows on the plugin's `NetworkSettingsCapability.networkSettingsUpdated`.
public protocol NetworkSettingsUI: ChainUI {
    /// The rows the Blockchain settings screen shows, after the plugin capability's own rows.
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
