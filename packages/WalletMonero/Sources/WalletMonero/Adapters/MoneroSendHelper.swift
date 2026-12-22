import Foundation
import MarketKit
import MoneroKit
import WalletCore

class MoneroSendHelper {
    // UI part

    static func caution(transactionError: Error, feeToken: Token) -> CautionNew {
        if let moneroError = transactionError as? MoneroCoreError {
            switch moneroError {
            case let .insufficientFunds(balance):
                let appValue = AppValue(token: feeToken, value: Decimal(string: balance) ?? 0)
                return CautionNew(.insufficientFeeBalance(appValue.formattedShort() ?? ""))
            default:
                return CautionNew(.error(transactionError.convertedError.smartDescription))
            }
        }

        return CautionNew(.error(transactionError.convertedError.smartDescription))
    }

    static func feeFields(
        fee: Decimal?,
        feeToken: Token,
        currency: Currency,
        feeTokenRate: Decimal?,
        priority: MoneroKit.SendPriority,
        identifier: String? = nil
    ) -> [SendField] {
        guard let fee else { return [] }

        let appValue = AppValue(token: feeToken, value: fee)
        let currencyValue = feeTokenRate.map { CurrencyValue(currency: currency, value: fee * $0) }

        var fields = [SendField]()

        if priority != .default {
            fields.append(contentsOf: [
                .levelValue(
                    title: String(localized: "monero.priority", bundle: .module),
                    value: priority.description,
                    level: priority.level
                ),
            ])
        }

        return fields + [
            .fee(
                title: .networkFee,
                amountData: .init(appValue: appValue, currencyValue: currencyValue),
                identifier: identifier
            ),
        ]
    }
}
