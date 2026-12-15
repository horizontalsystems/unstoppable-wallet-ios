import SwiftUI

/// Supplies the receive screens of the plugin's blockchains.
public protocol ReceiveCapability: BlockchainPlugin {
    /// The wallet's receive screen; nil for the generic one. Called on the main thread, from the view builders of the
    /// receive flow (not actor-isolated, as they are).
    func receiveAddressView(wallet: Wallet, onDismiss: (() -> Void)?) -> AnyView?
    /// The wallet's receive screen in a flow that has a navigation path, such as one that pushes a choice of address
    /// type; nil for the generic one. Called as `receiveAddressView(wallet:onDismiss:)` is.
    func receiveAddressView(wallet: Wallet, path: Binding<NavigationPath>, onDismiss: (() -> Void)?) -> AnyView?
    /// The copy-address item of the wallet's menu in the balance list, for a chain whose address to copy is not the
    /// adapter's `receiveAddress` (such as one generated after the wallet is prepared); nil for the generic item.
    /// The item calls `copy` with the address. Called on the main thread, from the menu's view builder.
    func copyAddressMenuItem(wallet: Wallet, adapter: IAdapter, copy: @escaping (String) -> Void) -> AnyView?
}

public extension ReceiveCapability {
    /// The screen pushes nothing: the path is not used.
    func receiveAddressView(wallet: Wallet, path _: Binding<NavigationPath>, onDismiss: (() -> Void)?) -> AnyView? {
        receiveAddressView(wallet: wallet, onDismiss: onDismiss)
    }

    /// The menu copies the adapter's receive address.
    func copyAddressMenuItem(wallet _: Wallet, adapter _: IAdapter, copy _: @escaping (String) -> Void) -> AnyView? {
        nil
    }
}
