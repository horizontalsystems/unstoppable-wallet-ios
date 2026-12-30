import MarketKit
import SwiftUI
import WalletCore
import WalletMonero

/// The Monero screens: the token page with accounts and the birthday height, the receive screen with subaddresses,
/// the node screen, the key rows of Private Keys and Public Keys, the send priority and the output selection.
final class MoneroUI: TokenPageUI, ReceiveUI, NetworkSettingsUI, KeyScreensUI, FeeSettingsUI, PreSendSettingsUI {
    private let plugin: MoneroPlugin

    /// Stores the plugin only: it is bootstrapped later, and every service it gives requires that.
    init(plugin: MoneroPlugin) {
        self.plugin = plugin
    }

    var pluginId: String {
        plugin.id
    }

    /// Every Monero wallet has the Monero page, with its accounts and birthday height.
    func tokenPageView(wallet: Wallet, adapter: IAdapter) -> AnyView? {
        guard let service = plugin.tokenPageService(wallet: wallet, adapter: adapter),
              let provider = plugin.birthdayInputProvider(blockchainType: .monero)
        else {
            return nil
        }

        return AnyView(MoneroWalletTokenView(wallet: wallet, service: service, birthdayInputProvider: provider))
    }

    /// The receive screen of a Monero wallet, with its subaddresses.
    func receiveAddressView(wallet: Wallet, path _: Binding<NavigationPath>, onDismiss: (() -> Void)?) -> AnyView? {
        guard wallet.token.blockchainType == .monero else {
            return nil
        }

        return AnyView(MoneroReceiveAddressView(wallet: wallet, onDismiss: onDismiss))
    }

    func networkSettingsItems() -> [NetworkSettingsItem] {
        let service = plugin.nodeSettings

        return [
            NetworkSettingsItem(
                blockchainType: .monero,
                title: service.currentNode.name,
                openStatEvent: .openBlockchainSettingsMonero,
                destination: { blockchain, isPresented in
                    AnyView(MoneroNetworkView(blockchain: blockchain, service: service, isPresented: isPresented))
                }
            ),
        ]
    }

    /// A Monero wallet that does not sync offers the node selection.
    func changeSourceDestination(wallet: Wallet) -> ((Binding<Bool>) -> AnyView)? {
        guard wallet.token.blockchainType == .monero else {
            return nil
        }

        let blockchain = wallet.token.blockchain
        let service = plugin.nodeSettings

        return { isPresented in
            AnyView(MoneroNetworkView(blockchain: blockchain, service: service, isPresented: isPresented))
        }
    }

    /// An account from a BIP39 phrase has the Monero private keys row, placed `.end`.
    func privateKeyItems(account: WalletCore.Account) -> [KeyScreenItem] {
        guard case .mnemonic = account.type else {
            return []
        }

        let plugin = plugin

        return [
            KeyScreenItem(
                title: "private_keys.monero_private_key".localized,
                description: "private_keys.monero_private_key.description".localized,
                statPage: .moneroPrivateKeys,
                testTag: TestTags.privateKeysMoneroPrivateKey,
                placement: .end,
                destination: { AnyView(MoneroKeyView(mode: .privateKeys) { try await plugin.privateKeys(account: account) }) }
            ),
        ]
    }

    /// An account from a BIP39 phrase has the Monero public keys row, placed `.end`.
    func publicKeyItems(account: WalletCore.Account) -> [KeyScreenItem] {
        guard case .mnemonic = account.type else {
            return []
        }

        // the screen keeps its read closure while it is open, so it holds the id and not the account with its secret
        let accountId = account.id

        return [
            KeyScreenItem(
                title: "public_keys.monero_public_key".localized,
                description: "public_keys.monero_public_key.description".localized,
                // logged by the screen itself, on page `.privateKeys` (parity with the UIKit screen)
                statPage: nil,
                testTag: TestTags.publicKeysMoneroPublicKey,
                placement: .end,
                destination: {
                    AnyView(
                        MoneroKeyView(mode: .publicKeys) {
                            guard let account = Core.shared.accountManager.account(id: accountId) else {
                                throw AccountSignerError.secretUnavailable
                            }

                            return MoneroKeys.publicKeys(accountType: account.type)
                        }
                        .onFirstAppear { stat(page: .privateKeys, event: .open(page: .moneroPublicKeys)) }
                    )
                }
            ),
        ]
    }

    /// The priority screen of a Monero send, for the fee data its send handler and swap quote give.
    func feeSettingsView(transactionService: ITransactionService, feeData: FeeData, feeToken: Token, currency: Currency, feeTokenRate: Decimal?) -> AnyView? {
        guard let service = plugin.feeSettingsService(transactionService: transactionService, feeData: feeData) else {
            return nil
        }

        return AnyView(MoneroFeeSettingsView(service: service, feeToken: feeToken, currency: currency, feeTokenRate: feeTokenRate))
    }

    /// The output selection of a Monero send.
    func preSendSettingsView(handler: IPreSendHandler, onChangeSettings: @escaping () -> Void) -> AnyView? {
        guard let service = plugin.sendSettingsService(handler: handler) else {
            return nil
        }

        // No ThemeNavigationStack wrapper: MoneroSendSettingsView opens its own
        return AnyView(MoneroSendSettingsView(service: service, onChangeSettings: onChangeSettings))
    }

    /// Builds no view: the check is whether the handler is Monero's.
    func hasPreSendSettingsView(handler: IPreSendHandler) -> Bool {
        plugin.sendSettingsService(handler: handler) != nil
    }
}
