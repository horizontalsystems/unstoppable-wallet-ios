import SwiftUI
import WalletCore
import WalletThorChain

/// Entry of the address of a node arranged with its operator elsewhere.
struct ThorChainNodeAddressView: View {
    private let service: ThorChainBondService
    private let onSelect: (String) -> Void

    @Binding private var isPresented: Bool
    @State private var text: String
    @FocusState private var focused: Bool

    /// `onSelect` gets the address in its canonical form.
    init(service: ThorChainBondService, nodeAddress: String?, isPresented: Binding<Bool>, onSelect: @escaping (String) -> Void) {
        self.service = service
        self.onSelect = onSelect
        _isPresented = isPresented
        _text = State(initialValue: nodeAddress ?? "")
    }

    private var address: String? {
        service.validNodeAddress(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var caution: CautionState {
        text.isEmpty || address != nil ? .none : .caution(Caution(text: "send.address.invalid_address".localized, type: .error))
    }

    var body: some View {
        ThemeNavigationStack {
            ThemeView {
                BottomGradientWrapper {
                    ScrollView {
                        ThemeInput(
                            caution: caution,
                            buttons: ThemeInputButton.shortcuts(
                                isEmpty: text.isEmpty,
                                whenEmpty: [
                                    .scan(identifier: TestTags.thorchainBondNodeAddressScan) { text = $0.pastedSingleLine },
                                    .paste(identifier: TestTags.thorchainBondNodeAddressPaste) { text = $0.pastedSingleLine },
                                ],
                                deleteIdentifier: TestTags.thorchainBondNodeAddressClear,
                                onDelete: { text = "" }
                            )
                        ) {
                            InputTextView(placeholder: "thorchain.bond.enter_node".localized, multiline: true, text: $text)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .focused($focused)
                                .accessibilityIdentifier(TestTags.thorchainBondNodeAddressInput)
                        }
                        .padding(EdgeInsets(top: .margin12, leading: .margin16, bottom: .margin32, trailing: .margin16))
                    }
                } bottomContent: {
                    ThemeButton(text: "button.done".localized) {
                        if let address {
                            onSelect(address)
                            isPresented = false
                        }
                    }
                    .disabled(address == nil)
                    .accessibilityIdentifier(TestTags.thorchainBondNodeAddressDone)
                }
            }
            .navigationTitle("thorchain.bond.node".localized)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: { isPresented = false }) {
                        Image("close")
                    }
                    .accessibilityIdentifier(TestTags.thorchainBondNodeAddressClose)
                }
            }
            .onAppear { focused = true }
        }
    }
}
