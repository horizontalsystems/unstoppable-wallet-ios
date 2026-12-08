import SwiftUI

/// Supplies the receive screens of the plugin's blockchains.
public protocol ReceiveCapability: BlockchainPlugin {
    /// The wallet's receive screen; nil for the generic one. Called on the main thread, from the view builders of the
    /// receive flow (not actor-isolated, as they are).
    func receiveAddressView(wallet: Wallet, onDismiss: (() -> Void)?) -> AnyView?
    /// The wallet's receive screen in a flow that has a navigation path, such as one that pushes a choice of address
    /// type; nil for the generic one. Called as `receiveAddressView(wallet:onDismiss:)` is.
    func receiveAddressView(wallet: Wallet, path: Binding<NavigationPath>, onDismiss: (() -> Void)?) -> AnyView?
}

public extension ReceiveCapability {
    /// The screen pushes nothing: the path is not used.
    func receiveAddressView(wallet: Wallet, path _: Binding<NavigationPath>, onDismiss: (() -> Void)?) -> AnyView? {
        receiveAddressView(wallet: wallet, onDismiss: onDismiss)
    }
}
