import SwiftUI

/// Supplies the token pages of the plugin's blockchains.
public protocol TokenPageCapability: BlockchainPlugin {
    /// The wallet's token page, given the wallet's adapter; nil for the generic one. Called on the main thread, from the
    /// view builder of the token page (not actor-isolated, as it is).
    func tokenPageView(wallet: Wallet, adapter: IAdapter) -> AnyView?
}
