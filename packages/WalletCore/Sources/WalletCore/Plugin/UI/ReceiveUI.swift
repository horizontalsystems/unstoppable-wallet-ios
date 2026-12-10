import SwiftUI

/// Supplies the receive screens of a plugin's blockchains.
public protocol ReceiveUI: ChainUI {
    /// The wallet's receive screen; nil for the generic one. `path` is the flow's navigation path, for a screen that
    /// pushes a choice of address type. Called from the view builders of the receive flow.
    func receiveAddressView(wallet: Wallet, path: Binding<NavigationPath>, onDismiss: (() -> Void)?) -> AnyView?
}
