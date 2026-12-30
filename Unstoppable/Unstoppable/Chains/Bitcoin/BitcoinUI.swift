import Foundation
import MarketKit
import SwiftUI
import WalletBitcoin
import WalletCore

/// The Bitcoin-family screens: the token page with the locked balance, the receive screen with used addresses, the
/// restore source, the extended key rows of Private Keys and Public Keys, the fee rate, the send settings with the
/// output selection, and the replacement of a pending transaction.
final class BitcoinUI: ReceiveUI, TokenPageUI, NetworkSettingsUI, KeyScreensUI, FeeSettingsUI, PreSendSettingsUI, ResendUI {
    private let plugin: BitcoinPlugin

    /// Stores the plugin only: it is bootstrapped later, and most of its services require that.
    init(plugin: BitcoinPlugin) {
        self.plugin = plugin
    }

    var pluginId: String {
        plugin.id
    }

    /// Asked only for the family's wallets.
    func receiveAddressView(wallet: Wallet, path _: Binding<NavigationPath>, onDismiss: (() -> Void)?) -> AnyView? {
        AnyView(HDReceiveAddressView(service: plugin.receiveAddressService(wallet: wallet), onDismiss: onDismiss))
    }

    func tokenPageView(wallet: Wallet, adapter: IAdapter) -> AnyView? {
        guard let service = plugin.tokenPageService(adapter: adapter) else {
            return nil
        }

        return AnyView(BitcoinWalletTokenView(wallet: wallet, service: service))
    }

    func networkSettingsItems() -> [NetworkSettingsItem] {
        let service = plugin.restoreSettings

        return service.blockchains.map { blockchain in
            NetworkSettingsItem(
                blockchainType: blockchain.type,
                title: service.restoreMode(blockchainType: blockchain.type).title(blockchain: blockchain),
                openStatEvent: .openBlockchainSettingsBtc(chainUid: blockchain.uid),
                destination: { blockchain, isPresented in
                    AnyView(BtcBlockchainSettingsView(blockchain: blockchain, service: service, isPresented: isPresented))
                }
            )
        }
    }

    /// A wallet that does not sync offers the restore source of its blockchain.
    func changeSourceDestination(wallet: Wallet) -> ((Binding<Bool>) -> AnyView)? {
        let service = plugin.restoreSettings

        guard let blockchain = service.blockchain(token: wallet.token) else {
            return nil
        }

        return { isPresented in
            AnyView(BtcBlockchainSettingsView(blockchain: blockchain, service: service, isPresented: isPresented))
        }
    }

    /// The BIP32 root key and the account extended private key, placed `.end`.
    func privateKeyItems(account: WalletCore.Account) -> [KeyScreenItem] {
        let modes = plugin.extendedKeyModes(accountType: account.type)
        var items = [KeyScreenItem]()

        if modes.contains(.bip32RootKey) {
            items.append(
                KeyScreenItem(
                    title: "private_keys.bip32_root_key".localized,
                    description: "private_keys.bip32_root_key.description".localized,
                    statPage: .bip32RootKey,
                    testTag: TestTags.privateKeysBip32RootKey,
                    placement: .end,
                    destination: extendedKeyDestination(mode: .bip32RootKey, account: account)
                )
            )
        }

        if modes.contains(.accountExtendedPrivateKey) {
            items.append(
                KeyScreenItem(
                    title: "private_keys.account_extended_private_key".localized,
                    description: "private_keys.account_extended_private_key.description".localized,
                    statPage: .accountExtendedPrivateKey,
                    testTag: TestTags.privateKeysAccountExtendedPrivateKey,
                    placement: .end,
                    destination: extendedKeyDestination(mode: .accountExtendedPrivateKey, account: account)
                )
            )
        }

        return items
    }

    /// The account extended public key.
    func publicKeyItems(account: WalletCore.Account) -> [KeyScreenItem] {
        guard plugin.extendedKeyModes(accountType: account.type).contains(.accountExtendedPublicKey) else {
            return []
        }

        return [
            KeyScreenItem(
                title: "public_keys.account_extended_public_key".localized,
                description: "public_keys.account_extended_public_key.description".localized,
                statPage: .accountExtendedPublicKey,
                testTag: TestTags.publicKeysAccountExtendedPublicKey,
                destination: extendedKeyDestination(mode: .accountExtendedPublicKey, account: account)
            ),
        ]
    }

    private func extendedKeyDestination(mode: BitcoinExtendedKeyMode, account: WalletCore.Account) -> () -> AnyView {
        let plugin = plugin
        return {
            AnyView(
                ExtendedKeyView(
                    service: plugin.extendedKeyService(
                        mode: mode,
                        account: account,
                        accountPublicKeys: Core.shared.accountPublicKeyManager,
                        signerProvider: Core.shared.signerProvider,
                        secretExporter: Core.shared.secretExporter
                    )
                )
            )
        }
    }

    /// The fee rate screen of a send or a swap.
    func feeSettingsView(transactionService: ITransactionService, feeData: FeeData, feeToken: Token, currency: Currency, feeTokenRate: Decimal?) -> AnyView? {
        guard let service = plugin.feeSettingsService(transactionService: transactionService, feeData: feeData) else {
            return nil
        }

        return AnyView(UtxoFeeSettingsView(service: service, feeToken: feeToken, currency: currency, feeTokenRate: feeTokenRate))
    }

    func preSendSettingsView(handler: IPreSendHandler, onChangeSettings: @escaping () -> Void) -> AnyView? {
        guard let service = plugin.sendSettingsService(handler: handler) else {
            return nil
        }

        return AnyView(
            ThemeNavigationStack {
                BitcoinSendSettingsView(service: service, onChangeSettings: onChangeSettings)
            }
        )
    }

    /// Builds no view: the check is whether the handler is the family's.
    func hasPreSendSettingsView(handler: IPreSendHandler) -> Bool {
        plugin.sendSettingsService(handler: handler) != nil
    }

    @MainActor
    func presentResend(record: TransactionRecord, adapter: ITransactionsAdapter, type: ResendTransactionType) throws -> Bool {
        guard let sendData = plugin.resendSendData(record: record, adapter: adapter, type: type) else {
            return false
        }

        let viewModel = SendViewModel(sendData: sendData)

        guard viewModel.handler != nil, let feeService = plugin.resendFeeService(transactionService: viewModel.transactionService) else {
            throw BitcoinResendError.unableToReplace
        }

        Coordinator.shared.present { isPresented in
            ThemeNavigationStack {
                BitcoinResendView(viewModel: viewModel, type: type, feeService: feeService) {
                    isPresented.wrappedValue = false
                }
            }
        }

        return true
    }
}
