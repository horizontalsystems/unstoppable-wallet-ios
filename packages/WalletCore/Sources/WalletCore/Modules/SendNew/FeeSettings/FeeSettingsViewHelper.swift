import EvmKit
import Foundation
import MarketKit
import SwiftUI

public class FeeSettingsViewHelper {
    public init() {}

    func feeAmount(gasPrice: GasPrice?, evmFeeData: EvmFeeData, feeToken: Token, currency: Currency, feeTokenRate: Decimal?) -> (FeeSettings.FeeValue, FeeSettings.FeeValue?, FeeSettings.FeeValue) {
        guard let l2AmountData = evmFeeData.l2AmountData(gasPrice: gasPrice, feeToken: feeToken, currency: currency, feeTokenRate: feeTokenRate) else {
            return (.none, nil, .none)
        }

        let l2Value = FeeSettings.FeeValue.value(
            primary: l2AmountData.appValue.formattedShort() ?? "",
            secondary: l2AmountData.currencyValue.flatMap { ValueFormatter.instance.formatShort(currencyValue: $0) } ?? "n/a".localized
        )

        var l1Value: FeeSettings.FeeValue?

        if let l1AmountData = evmFeeData.l1AmountData(feeToken: feeToken, currency: currency, feeTokenRate: feeTokenRate) {
            l1Value = FeeSettings.FeeValue.value(
                primary: l1AmountData.appValue.formattedShort() ?? "",
                secondary: l1AmountData.currencyValue.flatMap { ValueFormatter.instance.formatShort(currencyValue: $0) } ?? "n/a".localized
            )
        }

        return (l2Value, l1Value, .value(primary: evmFeeData.gasLimit.description, secondary: nil))
    }

    public func feeAmount(fee: Decimal?, feeToken: Token, currency: Currency, feeTokenRate: Decimal?) -> FeeSettings.FeeValue {
        guard let fee else {
            return FeeSettings.FeeValue.none
        }

        let appValue = AppValue(token: feeToken, value: fee)
        let currencyValue = feeTokenRate.map { CurrencyValue(currency: currency, value: fee * $0) }

        return .value(
            primary: appValue.formattedShort() ?? "",
            secondary: currencyValue.flatMap { ValueFormatter.instance.formatShort(currencyValue: $0) } ?? "n/a".localized
        )
    }

    public func row(title: String, feeValue: FeeSettings.FeeValue, infoDescription: InfoDescription) -> some View {
        Cell(
            middle: {
                MiddleTextIcon(text: title)
                    .modifier(Informed(infoDescription: infoDescription, horizontalPadding: 0))
            },
            right: {
                switch feeValue {
                case .spinner:
                    LoaderIcon(size: .iconSize20)
                case .none:
                    RightMultiText(
                        subtitleSB: "n/a".localized
                    )
                case let .value(primary, secondary):
                    RightMultiText(
                        subtitleSB: primary,
                        description: secondary
                    )
                }
            }
        )
    }

    public func headerRow(title: String, infoDescription: InfoDescription) -> some View {
        HStack(spacing: 0) {
            ThemeText(title, style: .subheadSB, colorStyle: .secondary)
                .modifier(Informed(infoDescription: infoDescription))

            Spacer()
        }
        .padding(.bottom, 12)
    }

    @MainActor
    public func inputNumberWithSteps(placeholder: String = "", text: Binding<String>, cautionState: Binding<FieldCautionState>, identifiers: StepIdentifiers? = nil, onTap: @escaping (StepChangeButtonsViewDirection) -> Void) -> some View {
        ThemeInput(
            state: .init(cautionState.wrappedValue),
            buttons: ThemeInputButton.steps(minusIdentifier: identifiers?.minus, plusIdentifier: identifiers?.plus, onTap: onTap)
        ) {
            let field = InputTextView(
                placeholder: placeholder,
                text: text
            )
            .keyboardType(.numberPad)
            .autocorrectionDisabled()

            if let identifiers {
                field.accessibilityIdentifier(identifiers.input)
            } else {
                field
            }
        }
    }
}

public extension FeeSettingsViewHelper {
    struct StepIdentifiers {
        let input: String
        let minus: String
        let plus: String

        public init(input: String, minus: String, plus: String) {
            self.input = input
            self.minus = minus
            self.plus = plus
        }
    }
}
