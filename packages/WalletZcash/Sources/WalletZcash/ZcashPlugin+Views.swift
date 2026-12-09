import SwiftUI
import WalletCore

extension ZcashPlugin: TokenPageCapability {
    /// Every ZEC wallet has the Zcash page, with its birthday height and shielding.
    public func tokenPageView(wallet: Wallet, adapter: IAdapter) -> AnyView? {
        guard let adapter = adapter as? ZcashAdapter else {
            return nil
        }

        return AnyView(ZcashWalletTokenView(wallet: wallet, adapter: adapter))
    }
}

extension ZcashPlugin: ReceiveCapability {
    /// Without a navigation path there is no address type to pick: the shielded address.
    public func receiveAddressView(wallet: Wallet, onDismiss: (() -> Void)?) -> AnyView? {
        guard wallet.token.blockchainType == .zcash else {
            return nil
        }

        return AnyView(ZcashReceiveAddressSelectView.addressView(wallet: wallet, addressType: .shielded, onDismiss: onDismiss))
    }

    /// The address type picker, or the shielded address alone for a viewing key without the transparent component.
    public func receiveAddressView(wallet: Wallet, path: Binding<NavigationPath>, onDismiss: (() -> Void)?) -> AnyView? {
        guard wallet.token.blockchainType == .zcash else {
            return nil
        }

        if ZcashAdapter.hasTransparentAddress(accountType: wallet.account.type) {
            return AnyView(ZcashReceiveAddressSelectView(wallet: wallet, path: path, onDismiss: onDismiss))
        }

        return AnyView(ZcashReceiveAddressSelectView.addressView(wallet: wallet, addressType: .shielded, onDismiss: onDismiss))
    }
}
