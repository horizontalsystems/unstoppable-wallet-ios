import SwiftUI
import WalletCore

extension XrpPlugin: ReceiveCapability {
    public func receiveAddressView(wallet: Wallet, onDismiss: (() -> Void)?) -> AnyView? {
        guard wallet.token.blockchainType == .xrp else {
            return nil
        }

        return AnyView(XrpReceiveAddressView(wallet: wallet, onDismiss: onDismiss))
    }
}

extension XrpPlugin: TokenPageCapability {
    /// The native XRP page shows the reserve; an issued token has the generic page.
    public func tokenPageView(wallet: Wallet, adapter: IAdapter) -> AnyView? {
        guard let adapter = adapter as? XrpAdapter else {
            return nil
        }

        return AnyView(XrpWalletTokenView(wallet: wallet, adapter: adapter))
    }
}
