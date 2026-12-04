import Foundation
import SwiftUI
import WalletCore

struct MoneroKeyView: View {
    @StateObject private var viewModel: MoneroKeyViewModel

    init(accountType: AccountType, mode: MoneroKeyViewModel.Mode) {
        _viewModel = StateObject(wrappedValue: MoneroKeyViewModel(accountType: accountType, mode: mode))
    }

    var body: some View {
        KeyScreenScaffold(
            title: viewModel.title,
            statPage: viewModel.statPage,
            buttonDisabled: viewModel.key.isEmpty,
            onButtonTap: { viewModel.copy() }
        ) {
            VStack(spacing: .margin24) {
                ListSection {
                    Cell(
                        middle: {
                            ThemeText(String(localized: "monero.key_types", bundle: .module), style: .body)
                        },
                        right: {
                            DropdownButton(text: viewModel.keyType.title, mode: .transparent) {
                                Coordinator.shared.present(type: .alert) { isPresented in
                                    OptionAlertView(
                                        title: String(localized: "monero.key_types", bundle: .module),
                                        viewItems: viewModel.keyTypeViewItems,
                                        onSelect: { index in
                                            viewModel.onSelectKeyType(index: index)
                                        },
                                        isPresented: isPresented
                                    )
                                }
                            }
                            .accessibilityIdentifier(TestTags.showMoneroKeyType)
                        }
                    )
                }

                VStack(spacing: .margin12) {
                    if viewModel.showingPrivateKeys {
                        AlertCardView(.init(text: "recovery_phrase.warning".localized(Self.appName), type: .caution, style: .inline))
                    }

                    KeyCardView(
                        text: viewModel.key,
                        hidden: viewModel.showingPrivateKeys && viewModel.hidden,
                        hint: String(localized: "monero_private_key.tap_to_show", bundle: .module),
                        alignment: .center,
                        onTap: viewModel.showingPrivateKeys ? { viewModel.toggleHidden() } : nil
                    )
                }
            }
        }
    }

    /// The app's bundle name, as the other key screens name the app.
    private static var appName: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String) ?? ""
    }
}
