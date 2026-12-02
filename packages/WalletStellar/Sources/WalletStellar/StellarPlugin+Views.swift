import SwiftUI
import WalletCore

extension StellarPlugin: ReceiveCapability {
    public func receiveAddressView(wallet: Wallet, onDismiss: (() -> Void)?) -> AnyView? {
        guard wallet.token.blockchainType == .stellar else {
            return nil
        }

        return AnyView(StellarReceiveAddressView(wallet: wallet, onDismiss: onDismiss))
    }
}

extension StellarPlugin: TokenPageCapability {
    /// Every Stellar wallet has the Stellar page; the locked balance shows on the native one only.
    public func tokenPageView(wallet: Wallet, adapter: IAdapter) -> AnyView? {
        guard let adapter = adapter as? StellarAdapter else {
            return nil
        }

        return AnyView(StellarWalletTokenView(wallet: wallet, stellarKit: adapter.stellarKit, asset: adapter.asset, balanceHiddenManager: balanceHiddenManager))
    }
}
