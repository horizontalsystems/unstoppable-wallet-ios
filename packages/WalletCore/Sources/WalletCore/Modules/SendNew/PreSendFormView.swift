import MarketKit
import SwiftUI

/// The form shared by the Standard and Private tabs of PreSendView: balance, amount/fiat input,
/// address, tab-specific fields and the Next button. The cautions and then the `footer` (the tab's info cards)
/// form the block at the bottom of the form area, above the button, hidden while the keyboard is up (see
/// BottomAnchoredScrollContent); a footer view supplies only its cards, without outer padding.
struct PreSendFormView<Fields: View, Footer: View>: View {
    @ObservedObject var viewModel: BasePreSendViewModel
    let addressVisible: Bool
    let autoFocus: Bool

    @Binding var path: NavigationPath
    @Binding var isPresented: Bool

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
        @ViewBuilder fields: @escaping (FocusState<PreSendFocusField?>.Binding) -> Fields,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.viewModel = viewModel
        self.addressVisible = addressVisible
        self.autoFocus = autoFocus
        _path = path
        _isPresented = isPresented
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
                            showsMax: viewModel.maxAmountEnabled || !viewModel.balancePercents.isEmpty,
                            identifiers: .init(balance: TestTags.sendBalance, percent: TestTags.sendPercent, max: TestTags.sendMax, clear: TestTags.sendClear)
                        )
                        .padding(.top, .margin16)
                        .padding(.horizontal, .margin16)

                        inputView()
                            .padding(.horizontal, .margin16)
                            .padding(.top, .margin16)
                            .padding(.bottom, .margin24)

                        if addressVisible {
                            SendInputSeparatorView()

                            Button(action: {
                                presentAddressPicker()
                            }) {
                                SendRecipientView(recipient: viewModel.recipient)
                                    .padding(.horizontal, .margin16)
                                    .frame(height: .iconSize40 + 2 * .margin24 + .heightOnePixel)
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
        .onTransitionEnd {
            // after the push, so the keyboard and the button above it rise together; a prefilled amount (payment link)
            // keeps the keyboard closed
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
            fiatIdentifier: TestTags.sendFiatInput
        )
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
            // the recipient's chain, under which the address is saved to the recent addresses after the send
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

        guard let addressToken = viewModel.addressToken else {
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
        @ViewBuilder fields: @escaping (FocusState<PreSendFocusField?>.Binding) -> Fields
    ) {
        self.init(viewModel: viewModel, addressVisible: addressVisible, autoFocus: autoFocus, path: path, isPresented: isPresented, fields: fields) {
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
