import SwiftUI
import WalletBitcoin
import WalletCore

struct ExtendedKeyView: View {
    @StateObject private var viewModel: ExtendedKeyViewModel

    /// `service` is created with the screen's state: the key rows build this view before it is opened, and no key is
    /// read until then.
    init(service: @autoclosure @escaping () -> BitcoinExtendedKeyService) {
        _viewModel = StateObject(wrappedValue: ExtendedKeyViewModel(service: service()))
    }

    var body: some View {
        let viewItem = viewModel.viewItem

        KeyScreenScaffold(
            title: viewModel.title,
            statPage: viewModel.statPage,
            buttonDisabled: viewModel.key.isEmpty,
            onButtonTap: { viewModel.copy() }
        ) {
            VStack(spacing: 0) {
                if viewItem.keyIsPrivate {
                    AlertCardView(.init(text: "recovery_phrase.warning".localized(BitcoinStrings.appName), type: .caution, style: .inline))
                        .padding(.bottom, .margin12)
                }

                ListSection {
                    controlRow(
                        title: "extended_key.purpose".localized,
                        value: viewItem.derivation,
                        switchable: viewItem.derivationSwitchable,
                        identifier: TestTags.showExtendedKeyPurpose
                    ) {
                        presentSelector(title: "extended_key.purpose".localized, viewItems: viewModel.derivationViewItems) { index in
                            viewModel.onSelectDerivation(index: index)
                        }
                    }

                    if let blockchain = viewItem.blockchain {
                        controlRow(
                            title: "extended_key.blockchain".localized,
                            value: blockchain,
                            switchable: viewItem.blockchainSwitchable,
                            identifier: TestTags.showExtendedKeyBlockchain
                        ) {
                            presentSelector(title: "extended_key.blockchain".localized, viewItems: viewModel.blockchainViewItems) { index in
                                viewModel.onSelectBlockchain(index: index)
                            }
                        }
                    }

                    if let account = viewItem.account {
                        controlRow(
                            title: "extended_key.account".localized,
                            value: account,
                            switchable: true,
                            identifier: TestTags.showExtendedKeyAccount,
                            infoDescription: "extended_key.account.description".localized
                        ) {
                            presentSelector(title: "extended_key.account".localized, viewItems: viewModel.accountViewItems) { index in
                                viewModel.onSelectAccount(index: index)
                            }
                        }
                    }
                }
                .padding(.bottom, .margin32)

                KeyCardView(
                    text: viewModel.key,
                    hidden: viewModel.failed || (viewItem.keyIsPrivate && viewModel.keyHidden),
                    hint: viewModel.cardHint(default: "extended_key.tap_to_show".localized),
                    onTap: viewModel.failed || viewItem.keyIsPrivate ? { viewModel.onTapKey() } : nil
                )
            }
        }
    }

    private func controlRow(title: String, value: String, switchable: Bool, identifier: String, infoDescription: String? = nil, onSelect: @escaping () -> Void) -> some View {
        Cell(
            middle: {
                if let infoDescription {
                    Button {
                        Coordinator.shared.present(info: InfoDescription(title: title, description: infoDescription))
                    } label: {
                        HStack(spacing: .margin8) {
                            ThemeText(title, style: .body)
                            ThemeImage("information", size: .iconSize20, colorStyle: .secondary)
                        }
                    }
                    .buttonStyle(.borderless)
                } else {
                    ThemeText(title, style: .body)
                }
            },
            right: {
                if switchable {
                    DropdownButton(text: value, mode: .transparent, action: onSelect)
                        .accessibilityIdentifier(identifier)
                } else {
                    ThemeText(value, style: .subhead, colorStyle: .secondary)
                }
            }
        )
    }

    private func presentSelector(title: String, viewItems: [AlertViewItem], onSelect: @escaping (Int) -> Void) {
        Coordinator.shared.present(type: .alert) { isPresented in
            OptionAlertView(
                title: title,
                viewItems: viewItems,
                onSelect: onSelect,
                isPresented: isPresented
            )
        }
    }
}
