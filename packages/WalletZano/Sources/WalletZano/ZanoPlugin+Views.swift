import SwiftUI
import WalletCore

extension ZanoPlugin: TokenPageCapability {
    /// Every Zano wallet has the Zano page, with its birthday height.
    public func tokenPageView(wallet: Wallet, adapter: IAdapter) -> AnyView? {
        guard adapter is ZanoAdapter else {
            return nil
        }

        return AnyView(ZanoWalletTokenView(wallet: wallet, restoreSettingsManager: restoreSettingsManager, adapterManager: adapterManager))
    }
}
