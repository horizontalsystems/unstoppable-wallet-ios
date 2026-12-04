import Foundation
import MarketKit
import WalletCore
import ZanoKit

class ZanoSendHelper {
    static func caution(transactionError: Error, feeToken: Token) -> CautionNew {
        let title: String
        let text: String

        if let handlerError = transactionError as? ZanoSendHandler.TransactionError {
            switch handlerError {
            case let .insufficientZanoBalance(balance):
                let appValue = AppValue(token: feeToken, value: balance)
                let balanceString = appValue.formattedShort()

                title = "fee_settings.errors.insufficient_balance".localized
                text = "fee_settings.errors.insufficient_balance.info".localized(balanceString ?? "")
            }
        } else if let zanoError = transactionError as? ZanoCoreError {
            switch zanoError {
            case let .insufficientFunds(balance):
                let appValue = AppValue(token: feeToken, value: Decimal(string: balance) ?? 0)
                let balanceString = appValue.formattedShort()

                title = "fee_settings.errors.insufficient_balance".localized
                text = "fee_settings.errors.insufficient_balance.info".localized(balanceString ?? "")
            default:
                title = "ethereum_transaction.error.title".localized
                text = transactionError.convertedError.smartDescription
            }
        } else {
            title = "ethereum_transaction.error.title".localized
            text = transactionError.convertedError.smartDescription
        }

        return CautionNew(title: title, text: text, type: .error)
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
                title: ComponentInformedTitle("fee_settings.network_fee".localized, info: .fee),
                amountData: .init(appValue: appValue, currencyValue: currencyValue),
                identifier: identifier
            ),
        ]
    }
}
