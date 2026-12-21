import Foundation
import MarketKit
import WalletCore
import ZanoKit

class ZanoSendHelper {
    static func caution(transactionError: Error, feeToken: Token) -> CautionNew {
        if let handlerError = transactionError as? ZanoSendHandler.TransactionError {
            switch handlerError {
            case let .insufficientZanoBalance(balance):
                let appValue = AppValue(token: feeToken, value: balance)
                return CautionNew(.insufficientFeeBalance(appValue.formattedShort() ?? ""))
            }
        } else if let zanoError = transactionError as? ZanoCoreError {
            switch zanoError {
            case let .insufficientFunds(balance):
                let appValue = AppValue(token: feeToken, value: Decimal(string: balance) ?? 0)
                return CautionNew(.insufficientFeeBalance(appValue.formattedShort() ?? ""))
            default:
                return CautionNew(.error(transactionError.convertedError.smartDescription))
            }
        } else {
            return CautionNew(.error(transactionError.convertedError.smartDescription))
        }
    }

    static func feeFields(
        fee: Decimal?,
        feeToken: Token,
        currency: Currency,
        feeTokenRate: Decimal?,
        identifier: String? = nil
    ) -> [SendField] {
        guard let fee else { return [] }

        let appValue = AppValue(token: feeToken, value: fee)
        let currencyValue = feeTokenRate.map { CurrencyValue(currency: currency, value: fee * $0) }

        return [
            .fee(
                title: .networkFee,
                amountData: .init(appValue: appValue, currencyValue: currencyValue),
                identifier: identifier
            ),
        ]
    }
}
