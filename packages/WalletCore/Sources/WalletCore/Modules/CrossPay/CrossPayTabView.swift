import MarketKit
import SwiftUI

/// The CrossPay tab of MultiSwapView: the token and amount the recipient gets, the recipient, and the token paid
/// with in the `You will pay` cell. The info card forms the block at the bottom of the form area, above the button,
/// hidden while the keyboard is up (see BottomAnchoredScrollContent).
struct CrossPayTabView: View {
    @ObservedObject var viewModel: CrossPayViewModel
    var focusedField: FocusState<MultiSwapView.FocusField?>.Binding
    /// called with the confirmation as it stands at the tap: the pushed screen never reads the live form
    let onProceed: (CrossPayConfirmation) -> Void

    var body: some View {
        BottomFloatingWrapper {
            ScrollView {
                BottomAnchoredScrollContent(hasCards: true) {
                    form()
                } cards: {
                    AlertCardView(.init(icon: "info_filled", title: "cross_pay.info.title".localized, text: "cross_pay.info.text".localized, type: .regular))
                }
            }
            .onTapGesture {
                focusedField.wrappedValue = nil
            }
            .accessibilityIdentifier(TestTags.swapCrossPayForm)
        } bottomContent: {
            buttonView()
        }
        .animation(.easeOut(duration: 0.25), value: focusedField.wrappedValue != nil)
        .onFirstAppear {
            // the provider catalog is fetched once the tab is shown, not at every app launch
            viewModel.syncAssetsIfRequired()
        }
        .onChange(of: viewModel.coinPrice == nil) { _, unavailable in
            // the rate is gone while the fiat amount is typed: the token amount takes the focus
            if unavailable, focusedField.wrappedValue == .fiat(.crossPay) {
                focusedField.wrappedValue = .amount(.crossPay)
            }
        }
    }

    private func form() -> some View {
        VStack(spacing: 0) {
            AvailableBalanceView(
                balance: nil,
                token: nil,
                maxEnabled: false,
                amountEntered: viewModel.amount != nil || !viewModel.input.amountString.isEmpty || !viewModel.input.fiatAmountString.isEmpty,
                onSelect: { _ in },
                onClear: {
                    viewModel.clearAmountIn()
                },
                percents: [],
                showsMax: false,
                title: "cross_pay.buy_to_send".localized,
                identifiers: .init(balance: TestTags.swapBalance, clear: TestTags.swapClear)
            )
            .padding(.top, .margin16)
            .padding(.horizontal, .margin16)

            SendInputView(
                token: viewModel.tokenOut,
                amountDecimals: viewModel.amountDecimals,
                amountString: viewModel.amountBinding,
                fiatAmountString: viewModel.fiatAmountBinding,
                coinPrice: viewModel.coinPrice,
                currency: viewModel.currency,
                focusedField: focusedField,
                amountField: .amount(.crossPay),
                fiatField: .fiat(.crossPay),
                amountIdentifier: TestTags.swapAmountOut,
                tokenIdentifier: TestTags.swapTokenOut,
                fiatIdentifier: TestTags.swapFiatOut
            ) {
                presentReceiveTokenSelect()
            }
            .padding(.horizontal, .margin16)
            .padding(.top, .margin16)
            .padding(.bottom, .margin24)

            SendInputSeparatorView()

            Button(action: {
                presentAddressPicker()
            }) {
                SendRecipientView(recipient: viewModel.recipient)
                    .padding(.horizontal, .margin16)
                    .frame(height: .iconSize40 + 2 * .margin24 + .heightOnePixel)
            }
            .accessibilityIdentifier(TestTags.swapRecipient)

            Color.themeBlade.frame(height: .heightOnePixel)

            payView()
        }
    }

    private func payView() -> some View {
        let (text, colorStyle) = payText

        return Button(action: {
            presentPayTokenSelect()
        }) {
            HStack(spacing: .margin16) {
                ThemeText("cross_pay.you_will_pay".localized, style: .subhead, colorStyle: .secondary)

                Spacer()

                HStack(spacing: .margin8) {
                    ThemeText(text, style: .subheadSB, colorStyle: colorStyle)
                        .lineLimit(1)
                        .minimumScaleFactor(AmountInputStyle.minimumScaleFactor)

                    ThemeImage("arrow_s_down", size: .iconSize20, colorStyle: .primary)
                }
            }
            .padding(.horizontal, .margin16)
            .padding(.vertical, .margin16)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier(TestTags.swapPayToken)
    }

    private var payText: (String, ColorStyle) {
        switch viewModel.formState.payText {
        case .selectToken:
            return ("cross_pay.select_token".localized, .brand)
        case .quoting:
            return ("cross_pay.quoting".localized, .andy)
        case let .amount(amount, insufficient):
            // an amount is shown only with a pay token
            return (viewModel.tokenIn.map { formatted(amount: amount, token: $0) } ?? "", insufficient ? .red : .primary)
        case let .error(title):
            return (title, .red)
        }
    }

    @ViewBuilder private func buttonView() -> some View {
        let state = buttonState

        ThemeButton(text: state.title, spinner: state.spinner, style: state.style) {
            proceed()
        }
        .disabled(state.disabled)
        .accessibilityIdentifier(TestTags.swapNext)
    }

    private var buttonState: (title: String, disabled: Bool, spinner: Bool, style: ThemeButton.Style) {
        switch viewModel.formState.button {
        case .noInternet: return ("alert.no_internet".localized, true, false, .primary)
        case .selectReceiveToken, .selectPayToken: return ("cross_pay.select_token".localized, true, false, .primary)
        case .enterAmount: return ("send.enter_amount".localized, true, false, .primary)
        case .enterAddress: return ("send.address.enter_address".localized, true, false, .primary)
        case let .error(title): return (title, true, false, .primary)
        case .tokenSyncing: return ("send.token_syncing".localized, true, true, .primary)
        case .tokenNotSynced: return ("send.token_not_synced".localized, true, false, .primary)
        case .quoting: return ("swap.quoting".localized, true, true, .primary)
        case let .stepRequired(title): return (title, false, false, .secondary)
        case let .stepPending(title): return (title, true, true, .secondary)
        case .insufficientBalance: return ("send.insufficient_balance".localized, true, false, .primary)
        case let .next(enabled): return ("send.next_button".localized, !enabled, false, .primary)
        }
    }

    private func proceed() {
        // the pay wallet's own step comes first: its screen is the handler's, not the confirmation
        if case .stepRequired = viewModel.formState.button, let handler = viewModel.paySpendStepHandler {
            // no screen for the step in this host: nothing opens and the step stays required, as after a dismiss
            guard SpendStepScreen.isAvailable(handler: handler) else {
                return
            }

            focusedField.wrappedValue = nil
            Coordinator.shared.present { isPresented in
                SpendStepScreen.view(handler: handler, isPresented: isPresented) {
                    viewModel.syncSpendStep()
                }
            }
            return
        }

        guard let data = viewModel.sendData, let resolvedAddress = viewModel.resolvedAddress else {
            return
        }

        focusedField.wrappedValue = nil

        let confirmation = CrossPayConfirmation(sendData: data.sendData, address: data.address, addressBlockchainType: viewModel.tokenOut?.blockchainType)

        if resolvedAddress.issueTypes.isEmpty {
            onProceed(confirmation)
        } else {
            Coordinator.shared.present(type: .bottomSheet) { isPresented in
                BottomSheetView(
                    items: [
                        .title(icon: ThemeImage.warning, title: "send.address.risky.title".localized),
                        .warning(text: "send.address.risky.description".localized),
                        .buttonGroup(.init(buttons: [
                            .init(style: .secondary, title: "send.continue_anyway".localized, identifier: TestTags.riskyAddressContinue) {
                                isPresented.wrappedValue = false
                                onProceed(confirmation)
                            },
                            .init(style: .secondary, mode: .transparent, title: "button.cancel".localized, identifier: TestTags.riskyAddressCancel) { isPresented.wrappedValue = false },
                        ])),
                    ]
                )
            }
        }
    }

    private func presentReceiveTokenSelect() {
        focusedField.wrappedValue = nil

        Coordinator.shared.present { isPresented in
            MultiSwapTokenSelectView(
                title: "cross_pay.choose_coin".localized,
                currentToken: $viewModel.selectedTokenOut,
                otherToken: viewModel.tokenIn,
                allowExternalReceive: true,
                excludeOtherToken: true,
                isPresented: isPresented
            )
        }
    }

    private func presentPayTokenSelect() {
        focusedField.wrappedValue = nil

        Coordinator.shared.present { isPresented in
            MultiSwapTokenSelectView(
                title: "cross_pay.pay_with".localized,
                currentToken: $viewModel.selectedTokenIn,
                otherToken: viewModel.tokenOut,
                allowExternalReceive: false,
                excludeOtherToken: true,
                isPresented: isPresented
            )
        }
    }

    private func presentAddressPicker() {
        focusedField.wrappedValue = nil

        // No recipient chain until a receive token is chosen: pick the token first.
        guard let tokenOut = viewModel.tokenOut else {
            presentReceiveTokenSelect()
            return
        }

        Coordinator.shared.present { isPresented in
            SendAddressViewWrapper(
                token: tokenOut,
                address: viewModel.resolvedAddress?.address,
                walletsPurpose: .swap,
                isPresented: isPresented
            ) { resolved in
                viewModel.set(address: resolved)
            }
        }
    }

    private func formatted(amount: Decimal, token: Token) -> String {
        let figure = ValueFormatter.instance.formatFull(value: amount, decimalCount: token.decimals) ?? "\(amount)"
        return "\(figure) \(token.coin.code)"
    }
}

/// A CrossPay payment as it stood when Next was tapped: what the pushed confirmation shows, held by the host
struct CrossPayConfirmation: Identifiable, Hashable {
    let id = UUID()
    let sendData: SendData
    let address: String?
    let addressBlockchainType: BlockchainType?

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
    }
}

/// The confirmation of a CrossPay payment, pushed by the host of MultiSwapView from a snapshot taken at Next
struct CrossPaySendDestinationView: View {
    let confirmation: CrossPayConfirmation
    let onFinish: () -> Void

    var body: some View {
        RegularSendView(sendData: confirmation.sendData, address: confirmation.address, addressBlockchainType: confirmation.addressBlockchainType) {
            HudHelper.instance.show(banner: .sent)
            onFinish()
        }
        .toolbarRole(.editor)
    }
}
