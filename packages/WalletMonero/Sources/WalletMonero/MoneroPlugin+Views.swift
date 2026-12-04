import SwiftUI
import WalletCore

extension MoneroPlugin: TokenPageCapability {
    /// Every Monero wallet has the Monero page, with its accounts and birthday height.
    public func tokenPageView(wallet: Wallet, adapter: IAdapter) -> AnyView? {
        guard adapter is MoneroAdapter else {
            return nil
        }

        return AnyView(MoneroWalletTokenView(wallet: wallet))
    }
}

extension MoneroPlugin: ReceiveCapability {
    /// The receive screen of a Monero wallet, with its subaddresses.
    public func receiveAddressView(wallet: Wallet, onDismiss: (() -> Void)?) -> AnyView? {
        guard wallet.token.blockchainType == .monero else {
            return nil
        }

        return AnyView(MoneroReceiveAddressView(wallet: wallet, onDismiss: onDismiss))
    }
}
