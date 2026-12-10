import SwiftUI

enum WalletTokenModule {
    @ViewBuilder static func view(wallet: Wallet) -> some View {
        let adapter = Core.shared.adapterManager.adapter(for: wallet)
        let registry = Core.shared.registry
        let blockchainType = wallet.token.blockchainType

        if let adapter, let view = registry.tokenPageUI(for: blockchainType)?.tokenPageView(wallet: wallet, adapter: adapter) {
            view
        } else if let adapter, let view = registry.tokenPageCapability(for: blockchainType)?.tokenPageView(wallet: wallet, adapter: adapter) {
            view
        } else if let adapter = adapter as? BitcoinBaseAdapter {
            BitcoinWalletTokenView(wallet: wallet, adapter: adapter)
        } else if let adapter = adapter as? BaseTronAdapter {
            TronWalletTokenView(wallet: wallet, adapter: adapter)
        } else {
            WalletTokenView(wallet: wallet)
        }
    }
}
