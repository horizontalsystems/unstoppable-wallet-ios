import Combine
import SwiftUI
import WalletCore
import WalletZcash

/// The Zcash screens: the token page with the birthday height, shielding and migration, the address-type picker,
/// the node row, the viewing-key row of Public Keys, the shield step of a send or a swap, and the screens the
/// package asks for (shielding and migration prompts, add node, resend).
final class ZcashUI: TokenPageUI, ReceiveUI, NetworkSettingsUI, KeyScreensUI, SpendStepUI {
    private let plugin: ZcashPlugin
    private var cancellables = Set<AnyCancellable>()

    /// Stores the plugin only: it is bootstrapped later, and every service it gives requires that.
    init(plugin: ZcashPlugin) {
        self.plugin = plugin
    }

    var pluginId: String {
        plugin.id
    }

    func start() {
        plugin.uiRequests
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.handle($0) }
            .store(in: &cancellables)
    }

    /// Main queue. A shielding or migration prompt is dropped when its account is no longer the active one: the request
    /// can wait in the main queue across an account switch.
    private func handle(_ request: ZcashUIRequest) {
        switch request {
        case let .shieldSuggested(sendData, accountId, onPresented):
            guard Self.isActive(accountId: accountId) else {
                return
            }

            ZcashPrompts.presentShield(
                title: "balance.token.transparent.detected.title".localized,
                description: "balance.token.transparent.detected.description".localized
            ) {
                sendData
            }
            // the coordinator presents on the next main-queue turn: the prompt is handed over, not yet on screen
            onPresented()

        case let .migrationSuggested(sendData, accountId):
            guard Self.isActive(accountId: accountId) else {
                return
            }

            ZcashPrompts.presentMigration(sendData: sendData)

        case .addNodeRequested:
            let plugin = plugin

            Coordinator.shared.present { isPresented in
                AddZcashNodeView(service: plugin.nodeSettings, isPresented: isPresented)
            }

        case let .resendRequested(sendData, address, onSent):
            Coordinator.shared.present { isPresented in
                RegularSendViewWrapper(sendData: sendData, address: address, isPresented: isPresented, onSuccess: onSent)
            }
        }
    }

    /// Every ZEC wallet has the Zcash page, with its birthday height and shielding.
    func tokenPageView(wallet: Wallet, adapter: IAdapter) -> AnyView? {
        guard let service = plugin.tokenPageService(wallet: wallet, adapter: adapter),
              let provider = plugin.birthdayInputProvider(blockchainType: .zcash)
        else {
            return nil
        }

        return AnyView(ZcashWalletTokenView(wallet: wallet, service: service, birthdayInputProvider: provider))
    }

    /// The address type picker, or the shielded address alone for a viewing key without the transparent component.
    func receiveAddressView(wallet: Wallet, path: Binding<NavigationPath>, onDismiss: (() -> Void)?) -> AnyView? {
        guard wallet.token.blockchainType == .zcash else {
            return nil
        }

        if plugin.hasTransparentAddress(accountType: wallet.account.type) {
            return AnyView(ZcashReceiveAddressSelectView(wallet: wallet, plugin: plugin, path: path, onDismiss: onDismiss))
        }

        return AnyView(ZcashReceiveAddressSelectView.addressView(wallet: wallet, plugin: plugin, kind: .shielded, onDismiss: onDismiss))
    }

    /// The shielded address generated for the menu, once it is ready; a disabled item until then.
    func copyAddressMenuItem(wallet _: Wallet, adapter: IAdapter, copy: @escaping (String) -> Void) -> AnyView? {
        guard let source = plugin.menuAddress(adapter: adapter) else {
            return nil
        }

        return AnyView(ZcashCopyAddressButton(source: source, copy: copy))
    }

    func networkSettingsItems() -> [NetworkSettingsItem] {
        [
            NetworkSettingsItem(
                blockchainType: .zcash,
                title: plugin.nodeSettings.currentNodeName,
                openStatEvent: .openBlockchainSettingsZcash,
                destination: { blockchain, isPresented in
                    AnyView(NodeNetworkView(blockchain: blockchain, isPresented: isPresented, stats: Self.nodeStats))
                }
            ),
        ]
    }

    /// A ZEC wallet that does not sync offers the node selection.
    func changeSourceDestination(wallet: Wallet) -> ((Binding<Bool>) -> AnyView)? {
        guard wallet.token.blockchainType == .zcash else {
            return nil
        }

        let blockchain = wallet.token.blockchain

        return { isPresented in
            AnyView(NodeNetworkView(blockchain: blockchain, isPresented: isPresented, stats: Self.nodeStats))
        }
    }

    /// The viewing key row, after every other row of the screen.
    func publicKeyItems(account: WalletCore.Account) -> [KeyScreenItem] {
        switch account.type {
        case .mnemonic, .zcashViewingKey: ()
        default: return []
        }

        let accountType = account.type

        return [
            KeyScreenItem(
                title: "public_keys.zcash_viewing_key".localized,
                description: "public_keys.zcash_viewing_key.description".localized,
                statPage: .zcashViewingKey,
                testTag: TestTags.publicKeysZcashViewingKey,
                placement: .last,
                destination: { AnyView(ZcashViewingKeyView(accountType: accountType)) }
            ),
        ]
    }

    /// The shield screen of the Zcash shield step; after the shielding is sent it refreshes the step, then calls
    /// `onSuccess`.
    func spendStepView(handler: ISpendStepHandler, isPresented _: Binding<Bool>, onSuccess: @escaping () -> Void) -> AnyView? {
        guard let step = plugin.shieldStep(handler: handler) else {
            return nil
        }

        return AnyView(
            ThemeNavigationStack {
                ShieldSendView(sendData: step.sendData) {
                    Task { @MainActor in
                        await step.completed()
                        onSuccess()
                    }
                }
            }
        )
    }

    /// Builds no view: the check is whether the handler is the Zcash shield step's.
    func hasSpendStepView(handler: ISpendStepHandler) -> Bool {
        plugin.shieldStep(handler: handler) != nil
    }

    private static func isActive(accountId: String) -> Bool {
        Core.shared.accountManager.activeAccount?.id == accountId
    }

    private static var nodeStats: NodeNetworkStats {
        NodeNetworkStats(
            page: .blockchainSettingsZcash,
            switchNode: { _ in .switchZcashNode },
            openAddNode: .openBlockchainSettingsZcashAdd,
            deleteCustomNode: .deleteCustomZcashNode
        )
    }
}

/// The menu item of the balance list that copies the shielded address. Plain `Button`, `Text` and `Image`: a context
/// menu item renders only system controls, and it must look like WalletCore's generic item next to it.
private struct ZcashCopyAddressButton: View {
    @ObservedObject var source: ZcashMenuAddress
    let copy: (String) -> Void

    var body: some View {
        let address = source.address

        Button {
            if let address, source.isCurrent(address) {
                copy(address)
            }
        } label: {
            Text("balance.copy_address".localized)
            if let address {
                Text(address.shortened)
            }
            Image("copy")
        }
        .disabled(address == nil)
        .accessibilityIdentifier(TestTags.balanceCopyAddress)
    }
}
