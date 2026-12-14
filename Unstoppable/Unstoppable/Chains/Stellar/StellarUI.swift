import MarketKit
import SwiftUI
import WalletCore
import WalletStellar

/// The Stellar screens: the receive screen with the trustline activation, the token page with the locked balance, the
/// secret key row of Private Keys, and the trustline activation step of a swap.
final class StellarUI: ReceiveUI, TokenPageUI, KeyScreensUI, PreSwapUI {
    private let plugin: StellarPlugin

    init(plugin: StellarPlugin) {
        self.plugin = plugin
    }

    var pluginId: String {
        plugin.id
    }

    func receiveAddressView(wallet: Wallet, path _: Binding<NavigationPath>, onDismiss: (() -> Void)?) -> AnyView? {
        guard wallet.token.blockchainType == .stellar else {
            return nil
        }

        return AnyView(StellarReceiveAddressView(wallet: wallet, onDismiss: onDismiss))
    }

    /// Every Stellar wallet has the Stellar page; the locked balance shows on the native one only.
    func tokenPageView(wallet: Wallet, adapter: IAdapter) -> AnyView? {
        guard let service = StellarTokenPageService(adapter: adapter) else {
            return nil
        }

        return AnyView(StellarWalletTokenView(wallet: wallet, service: service))
    }

    func privateKeyItems(account: WalletCore.Account) -> [KeyScreenItem] {
        let accountType = account.type

        guard StellarKeys.holdsSecretKey(accountType: accountType) else {
            return []
        }

        return [
            KeyScreenItem(
                title: "private_keys.stellar_secret_key".localized,
                description: "private_keys.stellar_secret_key.description".localized,
                statPage: .stellarSecretKey,
                testTag: TestTags.privateKeysStellarSecretKey
            ) {
                AnyView(
                    SecretKeyView(
                        title: "stellar_secret_key.title".localized,
                        hint: "stellar_secret_key.tap_to_show".localized,
                        statPage: .stellarSecretKey,
                        copyEvent: .copyStellarSecretKey
                    ) {
                        StellarKeys.secretSeed(accountType: accountType)
                    }
                )
            },
        ]
    }

    /// Trustline activation as an inline pre-swap step: tapping the button presents the standard send
    /// confirmation for a `changeTrust` op (fee + slide to confirm), and on success the quotes re-sync
    /// so the button flips to "Next". Returns nil when `step` is not a StellarActivationStep.
    func preSwapView(step: MultiSwapPreSwapStep, tokenOut: Token, isPresented: Binding<Bool>, onSuccess: @escaping () -> Void) -> AnyView? {
        guard let step = step as? StellarActivationStep else {
            return nil
        }

        let view = RegularSendView(sendData: step.sendData(tokenOut: tokenOut)) { [plugin] in
            // ORDER MATTERS: keep the sheet up (the slide button sits in its success state) and
            // wait until the kit shows the trustline (≤5s) BEFORE dismissing + re-quoting.
            // Dismissing first paraded every intermediate state — the stale "Activate" button,
            // the HUD, then a full-screen requote — as rapid UI flashes. This way the page
            // revealed on dismissal is already re-quoting and resolves straight to "Next".
            Task {
                await plugin.awaitTrustline(step: step)
                await MainActor.run {
                    HudHelper.instance.show(banner: .sent)
                    onSuccess()
                    isPresented.wrappedValue = false
                }
            }
        }

        return AnyView(ThemeNavigationStack { view })
    }
}
