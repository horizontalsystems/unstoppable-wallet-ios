import MarketKit
import SwiftUI
import WalletCore

/// What the amount is taken from, with the percent chips, and the amount in RUNE and in the base currency.
struct ThorChainBondAmountView: View {
    @ObservedObject var input: ThorChainBondAmountInput
    let token: Token
    let availableBalance: Decimal?
    /// What the percents are taken of, when that is not all of `availableBalance`.
    var percentBase: Decimal?
    let focusedField: FocusState<Field?>.Binding
    let identifiers: AvailableBalanceView.Identifiers
    let amountIdentifier: String
    let fiatIdentifier: String

    var body: some View {
        VStack(spacing: 0) {
            AvailableBalanceView(
                balance: availableBalance,
                token: token,
                maxEnabled: true,
                amountEntered: !input.isEmpty,
                onSelect: { percent in
                    focusedField.wrappedValue = nil

                    if let base = percentBase ?? availableBalance {
                        input.set(percent: percent, of: base)
                    }
                },
                onClear: {
                    input.clear()
                },
                identifiers: identifiers
            )
            .padding(.top, .margin16)
            .padding(.horizontal, .margin16)

            SendInputView(
                token: token,
                amountDecimals: token.decimals,
                amountString: $input.amountString,
                fiatAmountString: $input.fiatAmountString,
                coinPrice: input.coinPrice,
                currency: input.currency,
                focusedField: focusedField,
                amountField: .amount,
                fiatField: .fiatAmount,
                amountIdentifier: amountIdentifier,
                fiatIdentifier: fiatIdentifier
            )
            .padding(.horizontal, .margin16)
            .padding(.top, .margin16)
            .padding(.bottom, .margin24)

            HorizontalDivider()
        }
    }

    enum Field: Hashable {
        case amount
        case fiatAmount
    }
}
