import SwiftUI

/// Supplies the receive screens of the plugin's blockchains.
public protocol ReceiveCapability: BlockchainPlugin {
    /// The wallet's receive screen; nil for the generic one. Called on the main thread, from the view builders of the
    /// receive flow (not actor-isolated, as they are).
    func receiveAddressView(wallet: Wallet, onDismiss: (() -> Void)?) -> AnyView?
}
