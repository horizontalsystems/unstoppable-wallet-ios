import MarketKit
import SwiftUI

/// Available balance, the You Pay / You Get boxes and the interchange button, bound to one swap view
/// model. Shared by the Standard and Private tabs of MultiSwapView, each with its own view model.
struct MultiSwapInputSection: View {
    @ObservedObject var viewModel: MultiSwapViewModel
    let tab: MultiSwapTab
    var focusedField: FocusState<MultiSwapView.FocusField?>.Binding
    let allowExternalReceive: Bool

    var body: some View {
        VStack(spacing: 0) {
            AvailableBalanceView(
                // a balance read mid-sync is not the real one yet
                balance: viewModel.tokenInWalletState == .ready ? viewModel.availableBalance : nil,
                token: viewModel.tokenIn,
                // MAX fills the whole balance: not offered for a token paying its own fee, which the swap does not reserve
                maxEnabled: viewModel.tokenInWalletState == .ready && viewModel.percentAllAvailable,
                amountEntered: viewModel.amountIn != nil || !viewModel.amountString.isEmpty || !viewModel.fiatAmountString.isEmpty,
                onSelect: { percent in
                    viewModel.setAmountIn(percent: percent)
                    focusedField.wrappedValue = nil
                },
                onClear: {
                    viewModel.clearAmountIn()
                },
                identifiers: .init(balance: TestTags.swapBalance, percent: TestTags.swapPercent, max: TestTags.swapMax, clear: TestTags.swapClear)
            )
            .padding(.top, 16)
            .padding(.horizontal, 16)

            amountsView()
        }
        .onChange(of: viewModel.coinPriceIn == nil) { _, unavailable in
            // the rate is gone while the fiat amount is typed: the token amount takes the focus
            if unavailable, focusedField.wrappedValue == .fiat(tab) {
                focusedField.wrappedValue = .amount(tab)
            }
        }
    }

    private func amountsView() -> some View {
        VStack(spacing: 0) {
            boxInView()
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 24)

            boxSeparatorView()

            boxOutView()
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 24)

            Color.themeBlade.frame(height: .heightOnePixel)
        }
    }

    private func boxInView() -> some View {
        SendInputView(
            token: viewModel.tokenIn,
            amountDecimals: viewModel.amountInDecimals,
            amountString: $viewModel.amountString,
            fiatAmountString: $viewModel.fiatAmountString,
            coinPrice: viewModel.coinPriceIn,
            currency: viewModel.currency,
            focusedField: focusedField,
            amountField: .amount(tab),
            fiatField: .fiat(tab),
            amountIdentifier: TestTags.swapAmountIn,
            tokenIdentifier: TestTags.swapTokenIn,
            fiatIdentifier: TestTags.swapFiatIn
        ) {
            Coordinator.shared.present { isPresented in
                MultiSwapTokenSelectView(
                    title: "swap.you_pay".localized,
                    currentToken: $viewModel.tokenIn,
                    otherToken: viewModel.tokenOut,
                    isPresented: isPresented
                )
            }
        }
    }

    private func boxSeparatorView() -> some View {
        Color.themeBlade.frame(height: .heightOnePixel)
            .overlay {
                IconButton(icon: "arrow_m_down", style: .secondary, size: .small) {
                    viewModel.interchange()
                }
                .disabled(viewModel.externalRecipientRequired)
                .accessibilityIdentifier(TestTags.swapSwitch)
            }
    }

    /// The Out amount as drawn, or nil for the "0" placeholder
    private var formattedAmountOut: String? {
        guard let amountOut = viewModel.amountOut, let tokenOut = viewModel.tokenOut else {
            return nil
        }

        return ValueFormatter.instance.formatFull(value: amountOut, decimalCount: tokenOut.decimals)
    }

    /// The price impact shown beside the Out fiat amount: only above the low level
    private var priceImpactText: (text: String, colorStyle: ColorStyle)? {
        guard let priceImpact = viewModel.priceImpact else {
            return nil
        }

        let level = MultiSwapViewModel.PriceImpactLevel(priceImpact: abs(priceImpact))

        switch level {
        case .negligible, .low: return nil
        default: return ("(\(PriceImpact.display(value: priceImpact)))", level.valueLevel.colorStyle)
        }
    }

    private var fiatOutText: String {
        "\(viewModel.currency.symbol)\((viewModel.fiatAmountOut ?? 0).description)"
    }

    /// The width the Out column needs for its content at full size, measured from the same strings and fonts the
    /// column draws: the amount (or its "0"), or the fiat line under it, whichever is wider
    private var amountOutContentWidth: CGFloat {
        let amountWidth = AmountInputStyle.textWidth(formattedAmountOut ?? "0", font: AmountInputStyle.amountFonts[0])
        let fiatWidth: CGFloat

        if viewModel.tokenOut == nil {
            fiatWidth = AmountInputStyle.textWidth("\(viewModel.currency.symbol)0", font: .body)
        } else if viewModel.rateOut == nil {
            fiatWidth = FiatUnavailableView.contentWidth(currencySymbol: viewModel.currency.symbol)
        } else {
            fiatWidth = AmountInputStyle.textWidth(fiatOutText, font: .body)
                + (priceImpactText.map { .margin8 + AmountInputStyle.textWidth($0.text, font: .body) } ?? 0)
        }

        return max(amountWidth, fiatWidth)
    }

    private func boxOutView() -> some View {
        AmountBoxLayout(amountContentWidth: amountOutContentWidth) {
            TokenSelectorButton(token: viewModel.tokenOut) {
                Coordinator.shared.present { isPresented in
                    MultiSwapTokenSelectView(
                        title: "swap.you_get".localized,
                        currentToken: $viewModel.tokenOut,
                        otherToken: viewModel.tokenIn,
                        allowExternalReceive: allowExternalReceive,
                        isPresented: isPresented
                    )
                }
            }
            .accessibilityIdentifier(TestTags.swapTokenOut)

            VStack(alignment: .trailing, spacing: 0) {
                if let formatted = formattedAmountOut {
                    ThemeText(formatted, style: .headline1)
                        .lineLimit(1)
                        .minimumScaleFactor(AmountInputStyle.minimumScaleFactor)
                        .accessibilityIdentifier(TestTags.swapAmountOut)
                } else {
                    ThemeText("0", style: .headline1, colorStyle: .secondary)
                        .accessibilityIdentifier(TestTags.swapAmountOut)
                }

                if viewModel.tokenOut != nil {
                    if viewModel.rateOut != nil {
                        // no leading spacer: the column is trailing-aligned, and the line is exactly what is measured
                        HStack(spacing: .margin8) {
                            ThemeText(fiatOutText, style: .body, colorStyle: viewModel.fiatAmountOut == nil ? .andy : .secondary)
                                .lineLimit(1)
                                .frame(height: AmountInputStyle.fiatRowHeight)
                                .accessibilityIdentifier(TestTags.swapFiatOut)

                            if let priceImpactText {
                                // the fiat value gives way first when the column is capped narrower than the line
                                ThemeText(priceImpactText.text, style: .body, colorStyle: priceImpactText.colorStyle)
                                    .lineLimit(1)
                                    .layoutPriority(1)
                            }
                        }
                    } else {
                        FiatUnavailableView(currencySymbol: viewModel.currency.symbol, identifier: TestTags.swapFiatOut)
                    }
                } else {
                    ThemeText("\(viewModel.currency.symbol)0", style: .body, colorStyle: .andy)
                        .frame(height: AmountInputStyle.fiatRowHeight)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}
