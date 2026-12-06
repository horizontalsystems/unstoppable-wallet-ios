import SwiftUI

enum WalletTokenModule {
    @ViewBuilder static func view(wallet: Wallet) -> some View {
        #if canImport(ZODLSwiftWalletSDK) && canImport(MoneroKit)
            if let adapter = Core.shared.adapterManager.adapter(for: wallet),
               let view = Core.shared.registry.tokenPageCapability(for: wallet.token.blockchainType)?.tokenPageView(wallet: wallet, adapter: adapter)
            {
                view
            } else if let adapter = Core.shared.adapterManager.adapter(for: wallet) as? BitcoinBaseAdapter {
                BitcoinWalletTokenView(wallet: wallet, adapter: adapter)
            } else if let adapter = Core.shared.adapterManager.adapter(for: wallet) as? ZcashAdapter {
                ZcashWalletTokenView(wallet: wallet, adapter: adapter)
            } else if let adapter = Core.shared.adapterManager.adapter(for: wallet) as? BaseTronAdapter {
                TronWalletTokenView(wallet: wallet, adapter: adapter)
            } else if Core.shared.adapterManager.adapter(for: wallet) is MoneroAdapter {
                MoneroWalletTokenView(wallet: wallet)
            } else {
                WalletTokenView(wallet: wallet)
            }
        #else
            // Zcash and Monero have no Mac Catalyst build, so the Mac app has no token page for them
            if let adapter = Core.shared.adapterManager.adapter(for: wallet),
               let view = Core.shared.registry.tokenPageCapability(for: wallet.token.blockchainType)?.tokenPageView(wallet: wallet, adapter: adapter)
            {
                view
            } else if let adapter = Core.shared.adapterManager.adapter(for: wallet) as? BitcoinBaseAdapter {
                BitcoinWalletTokenView(wallet: wallet, adapter: adapter)
            } else if let adapter = Core.shared.adapterManager.adapter(for: wallet) as? BaseTronAdapter {
                TronWalletTokenView(wallet: wallet, adapter: adapter)
            } else {
                WalletTokenView(wallet: wallet)
            }
        #endif
    }
}
