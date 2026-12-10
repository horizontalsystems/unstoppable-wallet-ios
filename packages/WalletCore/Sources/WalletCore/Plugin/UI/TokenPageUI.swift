import SwiftUI

/// Supplies the token pages of a plugin's blockchains.
public protocol TokenPageUI: ChainUI {
    /// The wallet's token page, given the wallet's adapter; nil for the generic one. Called from the view builder of
    /// the token page.
    func tokenPageView(wallet: Wallet, adapter: IAdapter) -> AnyView?
}
