import SwiftUI

/// Supplies the receive screens of a plugin's blockchains.
public protocol ReceiveUI: ChainUI {
    /// The wallet's receive screen; nil for the generic one. `path` is the flow's navigation path, for a screen that
    /// pushes a choice of address type. Called from the view builders of the receive flow.
    func receiveAddressView(wallet: Wallet, path: Binding<NavigationPath>, onDismiss: (() -> Void)?) -> AnyView?
    /// The copy-address item of the wallet's menu in the balance list, for a chain whose address to copy is not the
    /// adapter's `receiveAddress`; nil for the generic item. The item calls `copy` with the address. Called on the
    /// main thread, from the menu's view builder.
    func copyAddressMenuItem(wallet: Wallet, adapter: IAdapter, copy: @escaping (String) -> Void) -> AnyView?
}

public extension ReceiveUI {
    /// The menu copies the adapter's receive address.
    func copyAddressMenuItem(wallet _: Wallet, adapter _: IAdapter, copy _: @escaping (String) -> Void) -> AnyView? {
        nil
    }
}
