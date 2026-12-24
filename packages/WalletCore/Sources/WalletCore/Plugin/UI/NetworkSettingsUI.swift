import SwiftUI

/// Supplies the Blockchain settings rows of a plugin's blockchains and the screen a sync error offers.
/// The screen refreshes its rows on the plugin's `NetworkSettingsCapability.networkSettingsUpdated`.
public protocol NetworkSettingsUI: ChainUI {
    /// The rows the Blockchain settings screen shows, placed among the built-in rows by their `placement`: `.standard`
    /// rows sorted with the built-in Bitcoin-family rows by blockchain order, `.afterSyncSources` rows after the
    /// built-in sync-source rows in plugin order, each plugin's in the order it returns them.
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
