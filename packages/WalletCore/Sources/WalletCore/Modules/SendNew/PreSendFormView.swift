import MarketKit
import SwiftUI

/// The form shared by the Standard, Private and Cross Pay tabs of PreSendView: balance, amount/fiat input,
/// address, tab-specific fields and the Next button. The cautions and then the `footer` (the tab's info cards)
/// form the block at the bottom of the form area, above the button, hidden while the keyboard is up (see
/// BottomAnchoredScrollContent); a footer view supplies only its cards, without outer padding.
struct PreSendFormView<Fields: View, Footer: View>: View {
    @ObservedObject var viewModel: BasePreSendViewModel
    let addressVisible: Bool
    let autoFocus: Bool

    @Binding var path: NavigationPath
    @Binding var isPresented: Bool

    /// When set, the input's token selector is tappable (the amount is in a user-selected token).
    let onSelectToken: (() -> Void)?

    let fields: (FocusState<PreSendFocusField?>.Binding) -> Fields
    let footer: () -> Footer

    @FocusState private var focusField: PreSendFocusField?

    /// `false` for a form made with the `Footer == EmptyView` initializer
    private var hasFooter: Bool {
        Footer.self != EmptyView.self
    }

    init(
        viewModel: BasePreSendViewModel,
        addressVisible: Bool,
        autoFocus: Bool,
        path: Binding<NavigationPath>,
        isPresented: Binding<Bool>,
        onSelectToken: (() -> Void)? = nil,
        @ViewBuilder fields: @escaping (FocusState<PreSendFocusField?>.Binding) -> Fields,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.viewModel = viewModel
        self.addressVisible = addressVisible
        self.autoFocus = autoFocus
        _path = path
        _isPresented = isPresented
        self.onSelectToken = onSelectToken
        self.fields = fields
        self.footer = footer
    }

    var body: some View {
        BottomFloatingWrapper {
            ScrollView {
                BottomAnchoredScrollContent(hasCards: !viewModel.cautions.isEmpty || hasFooter) {
                    VStack(spacing: 0) {
                        AvailableBalanceView(
                            balance: viewModel.availableBalance,
                            token: viewModel.token,
                            maxEnabled: viewModel.maxAmountEnabled,
                            amountEntered: viewModel.amount != nil || !viewModel.amountString.isEmpty || !viewModel.fiatAmountString.isEmpty,
                            onSelect: { percent in
                                viewModel.setAmountIn(percent: percent)
                                focusField = nil
                            },
                            onClear: {
                                viewModel.clearAmountIn()
                            },
                            percents: viewModel.balancePercents,
                            // Cross Pay has neither percents nor MAX: only the balance and, after input, Clear
                            showsMax: viewModel.maxAmountEnabled || !viewModel.balancePercents.isEmpty,
                            identifiers: .init(balance: TestTags.sendBalance, percent: TestTags.sendPercent, max: TestTags.sendMax, clear: TestTags.sendClear)
                        )
                        .padding(.top, 16)
                        .padding(.horizontal, 16)

                        inputView()
                            .padding(.horizontal, 16)
                            .padding(.top, 16)
                            .padding(.bottom, 24)

                        if addressVisible {
                            inputSeparatorView()

                            Button(action: {
                                presentAddressPicker()
                            }) {
                                addressView()
                                    .padding(.horizontal, 16)
                                    .frame(height: 89)
                            }
                            .accessibilityIdentifier(TestTags.sendRecipientRow)
                        }

                        Color.themeBlade.frame(height: .heightOnePixel)

                        fields($focusField)
                    }
                } cards: {
                    // A1: Send's caution cards keep the inline look
                    CautionCardsView(cautions: viewModel.cautions, style: .inline, identifier: TestTags.sendCaution)

                    footer()
                }
            }
            .onTapGesture {
                focusField = nil
            }
            .animation(.easeOut(duration: 0.25), value: viewModel.cautions.count)
        } bottomContent: {
            buttonView()
        }
        .animation(.easeOut(duration: 0.25), value: focusField != nil)
        .onChange(of: viewModel.coinPrice == nil) { _, unavailable in
            // the rate is gone while the fiat amount is typed: the token amount takes the focus
            if unavailable, focusField == .fiatAmount {
                focusField = .amount
            }
        }
        .onFirstAppear {
            // a prefilled amount (payment link) needs no typing: the keyboard stays closed
            if autoFocus, viewModel.amountString.isEmpty {
                focusField = .amount
            }
        }
    }

    private func inputView() -> some View {
        SendInputView(
            token: viewModel.inputToken,
            amountDecimals: viewModel.inputDecimals,
            amountString: $viewModel.amountString,
            fiatAmountString: $viewModel.fiatAmountString,
            coinPrice: viewModel.coinPrice,
            currency: viewModel.currency,
            focusedField: $focusField,
            amountField: .amount,
            fiatField: .fiatAmount,
            amountIdentifier: TestTags.sendAmountInput,
            fiatIdentifier: TestTags.sendFiatInput,
            onSelectToken: onSelectToken
        )
    }

    private func inputSeparatorView() -> some View {
        Color.themeBlade.frame(height: .heightOnePixel)
            .overlay {
                ThemeImage("arrow_m_down", size: 20)
                    .padding(6)
                    .background(Color.themeLawrence)
            }
    }

    private func addressView() -> some View {
        HStack(spacing: 16) {
            // a 32 glyph centred in the 40 column of the token icon above, as on Android
            ThemeImage(viewModel.contactName != nil ? "user_filled" : "wallet_filled", size: 32)
                .frame(width: 40, height: 40)

            HStack(spacing: 8) {
                if let address = viewModel.resolvedAddress {
                    if let contactName = viewModel.contactName {
                        VStack(alignment: .leading, spacing: 0) {
                            ThemeText(contactName, style: .headline1)
                                .lineLimit(1)
                            ThemeText(address.address.shortened, style: .body, colorStyle: address.issueTypes.isEmpty ? .secondary : .red)
                                .lineLimit(1)
                        }
                    } else {
                        ThemeText(address.address, style: .headline1, colorStyle: address.issueTypes.isEmpty ? .primary : .red)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                    }
                } else {
                    ThemeText("send.address_placeholder".localized, style: .headline1, colorStyle: .primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }

                ThemeImage("arrow_s_down", size: 20, colorStyle: .primary)
            }

            Spacer()
        }
    }

    @ViewBuilder private func buttonView() -> some View {
        let state = viewModel.buttonState

        ThemeButton(text: state.title, spinner: state.showProgress, style: state.style) {
            // the wallet's own step comes first: its screen is the handler's, not the confirmation
            if case .required = viewModel.spendStep, let handler = viewModel.spendStepHandler {
                // no screen for the step in this host: nothing opens and the step stays required, as after a dismiss
                guard SpendStepScreen.isAvailable(handler: handler) else {
                    return
                }

                focusField = nil
                Coordinator.shared.present { isPresented in
                    SpendStepScreen.view(handler: handler, isPresented: isPresented) {
                        viewModel.syncSpendStep()
                    }
                }
                return
            }

            guard let resolvedAddress = viewModel.resolvedAddress, let data = viewModel.sendData?.sendData else { return }

            let address = viewModel.sendData?.address
            // the recipient's chain, which for CrossPay is the destination token's, not the paid token's
            let addressBlockchainType = viewModel.addressToken?.blockchainType

            let proceedToSend = {
                if #available(iOS 17.0, *) {
                    focusField = nil
                    path.append(PreSendView.ConfirmationData(sendData: data, address: address, addressBlockchainType: addressBlockchainType))
                } else {
                    presentRegularSendView(sendData: data, address: address, addressBlockchainType: addressBlockchainType)
                }
            }
            if resolvedAddress.issueTypes.isEmpty {
                proceedToSend()
            } else {
                Coordinator.shared.present(type: .bottomSheet) { isPresented in
                    BottomSheetView(
                        items: [
                            .title(icon: ThemeImage.warning, title: "send.address.risky.title".localized),
                            .warning(text: "send.address.risky.description".localized),
                            .buttonGroup(.init(buttons: [
                                .init(style: .secondary, title: "send.continue_anyway".localized) {
                                    isPresented.wrappedValue = false
                                    proceedToSend()
                                },
                                .init(style: .secondary, mode: .transparent, title: "button.cancel".localized) { isPresented.wrappedValue = false },
                            ])),
                        ]
                    )
                }
            }
        }
        .disabled(state.disabled)
        .accessibilityIdentifier(state.identifier)
    }

    private func presentAddressPicker() {
        focusField = nil

        // No recipient chain until a token is chosen: pick the token first.
        guard let addressToken = viewModel.addressToken else {
            onSelectToken?()
            return
        }

        Coordinator.shared.present { isPresented in
            SendAddressViewWrapper(
                token: addressToken,
                fromAddress: viewModel.addressFromAddress,
                address: viewModel.resolvedAddress?.address,
                walletsPurpose: viewModel.addressWalletsPurpose,
                isPresented: isPresented
            ) { resolved in
                viewModel.set(address: resolved)
            }
        }
    }

    private func presentRegularSendView(sendData: SendData, address: String?, addressBlockchainType: BlockchainType?) {
        Coordinator.shared.present { regularSendPresented in
            RegularSendViewWrapper(
                sendData: sendData,
                address: address,
                addressBlockchainType: addressBlockchainType,
                isPresented: regularSendPresented,
                onSuccess: {
                    HudHelper.instance.show(banner: .sent)
                    isPresented = false
                }
            )
        }
    }
}

extension PreSendFormView where Footer == EmptyView {
    init(
        viewModel: BasePreSendViewModel,
        addressVisible: Bool,
        autoFocus: Bool,
        path: Binding<NavigationPath>,
        isPresented: Binding<Bool>,
        onSelectToken: (() -> Void)? = nil,
        @ViewBuilder fields: @escaping (FocusState<PreSendFocusField?>.Binding) -> Fields
    ) {
        self.init(viewModel: viewModel, addressVisible: addressVisible, autoFocus: autoFocus, path: path, isPresented: isPresented, onSelectToken: onSelectToken, fields: fields) {
            EmptyView()
        }
    }
}

enum PreSendFocusField: Hashable {
    case amount
    case fiatAmount
    case memo
    case destinationTag
}
