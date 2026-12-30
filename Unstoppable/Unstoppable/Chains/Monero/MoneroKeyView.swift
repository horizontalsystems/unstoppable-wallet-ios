import Foundation
import SwiftUI
import WalletCore
import WalletMonero

struct MoneroKeyView: View {
    @StateObject private var viewModel: MoneroKeyViewModel

    /// `keys` is read when the screen opens.
    init(mode: MoneroKeyViewModel.Mode, keys: @escaping @MainActor () async throws -> MoneroKeyPair?) {
        _viewModel = StateObject(wrappedValue: MoneroKeyViewModel(mode: mode, keys: keys))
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
                            ThemeText("monero.key_types".localized, style: .body)
                        },
                        right: {
                            DropdownButton(text: viewModel.keyType.title, mode: .transparent) {
                                Coordinator.shared.present(type: .alert) { isPresented in
                                    OptionAlertView(
                                        title: "monero.key_types".localized,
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
                        hidden: viewModel.failed || (viewModel.showingPrivateKeys && viewModel.hidden),
                        hint: viewModel.cardHint(default: "monero_private_key.tap_to_show".localized),
                        alignment: .center,
                        onTap: viewModel.failed || viewModel.showingPrivateKeys ? { viewModel.onTapKey() } : nil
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
