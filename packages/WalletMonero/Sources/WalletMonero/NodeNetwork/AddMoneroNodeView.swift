import MarketKit
import SwiftUI
import WalletCore

struct AddMoneroNodeView: View {
    @StateObject private var viewModel: AddMoneroNodeViewModel
    @Binding private var isPresented: Bool

    @FocusState private var focusedField: Field?
    @State private var passwordSecureLock = true
    /// the masked field is a UIKit text field that @FocusState does not track
    @State private var passwordFocused = false

    init(blockchainType: BlockchainType, isPresented: Binding<Bool>) {
        _viewModel = .init(wrappedValue: AddMoneroNodeViewModel(blockchainType: blockchainType))
        _isPresented = isPresented
    }

    var body: some View {
        ThemeNavigationStack {
            ThemeView {
                BottomGradientWrapper {
                    ScrollView {
                        VStack(spacing: 0) {
                            ListSectionHeader(text: String(localized: "add_monero_node.node_url", bundle: .module))

                            ThemeInput(
                                caution: viewModel.urlCautionState,
                                buttons: ThemeInputButton.shortcuts(
                                    isEmpty: viewModel.url.isEmpty,
                                    whenEmpty: [
                                        .scan(identifier: TestTags.moneroNodeUrlScan) { text in
                                            viewModel.url = text.trimmingCharacters(in: .whitespacesAndNewlines)
                                        },
                                        .paste(identifier: TestTags.moneroNodeUrlPaste) { string in
                                            viewModel.url = string.pastedSingleLine
                                        },
                                    ],
                                    deleteIdentifier: TestTags.moneroNodeUrlClear,
                                    onDelete: {
                                        viewModel.url = ""
                                    }
                                )
                            ) {
                                InputTextView(
                                    placeholder: String(localized: "add_monero_node.node_url", bundle: .module),
                                    text: $viewModel.url
                                )
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .focused($focusedField, equals: .url)
                                .accessibilityIdentifier(TestTags.moneroNodeUrlInput)
                            }

                            ListSectionHeader(text: String(localized: "add_monero_node.login", bundle: .module))
                                .padding(.top, .margin24)

                            ThemeInput(
                                buttons: ThemeInputButton.shortcuts(
                                    isEmpty: viewModel.login.isEmpty,
                                    whenEmpty: [
                                        .paste(identifier: TestTags.moneroNodeLoginPaste) { string in
                                            viewModel.login = string.pastedSingleLine
                                        },
                                    ],
                                    deleteIdentifier: TestTags.moneroNodeLoginClear,
                                    onDelete: {
                                        viewModel.login = ""
                                    }
                                )
                            ) {
                                InputTextView(
                                    placeholder: String(localized: "add_monero_node.login", bundle: .module),
                                    text: $viewModel.login
                                )
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .focused($focusedField, equals: .login)
                                .accessibilityIdentifier(TestTags.moneroNodeLoginInput)
                            }

                            ListSectionHeader(text: String(localized: "add_monero_node.password", bundle: .module))
                                .padding(.top, .margin32)

                            ThemeInput(
                                buttons: ThemeInputButton.shortcuts(
                                    isEmpty: viewModel.password.isEmpty,
                                    whenEmpty: [
                                        .paste(identifier: TestTags.moneroNodePasswordPaste) { string in
                                            viewModel.password = string.pastedSingleLine
                                        },
                                    ],
                                    deleteIdentifier: TestTags.moneroNodePasswordClear,
                                    onDelete: {
                                        viewModel.password = ""
                                    }
                                ) + [.secureToggle($passwordSecureLock, identifier: TestTags.moneroNodePasswordEye)]
                            ) {
                                InputTextView(
                                    placeholder: String(localized: "add_monero_node.password", bundle: .module),
                                    text: $viewModel.password
                                )
                                .secure($passwordSecureLock, identifier: TestTags.moneroNodePasswordInput, isFocused: $passwordFocused)
                            }
                        }
                        .padding(EdgeInsets(top: .margin12, leading: .margin16, bottom: .margin32, trailing: .margin16))
                    }
                    .onTapGesture {
                        focusedField = nil
                        passwordFocused = false
                    }
                } bottomContent: {
                    ThemeButton(text: "button.add".localized) {
                        viewModel.onTapAdd()
                    }
                }
            }
            .navigationTitle(String(localized: "add_monero_node.title", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: { isPresented = false }) {
                        Image("close")
                    }
                }
            }
            .onReceive(viewModel.finishPublisher) { _ in
                isPresented = false
            }
            .onAppear { focusedField = .url }
        }
    }
}

extension AddMoneroNodeView {
    private enum Field {
        case url
        case login
    }
}
