import BitcoinCore
import Foundation
import MarketKit

public class UtxoSendHelper {
    public static func amountData(fee: Decimal?, feeToken: Token, currency: Currency, feeTokenRate: Decimal?) -> AmountData? {
        guard let fee else {
            return nil
        }

        return AmountData(
            appValue: AppValue(token: feeToken, value: fee),
            currencyValue: feeTokenRate.map { CurrencyValue(currency: currency, value: fee * $0) }
        )
    }

    public static func feeFields(fee: Decimal?, feeToken: Token, currency: Currency, feeTokenRate: Decimal?, identifier: String? = nil) -> [SendField] {
        let amountData = amountData(fee: fee, feeToken: feeToken, currency: currency, feeTokenRate: feeTokenRate)

        return [
            .fee(
                title: ComponentInformedTitle("fee_settings.network_fee".localized, info: .fee),
                amountData: amountData,
                identifier: identifier
            ),
        ]
    }

    static func caution(transactionError: Error, feeToken: Token) -> CautionNew {
        let title: String
        let text: String

        if let error = transactionError as? BitcoinCoreErrors.SendValueErrors {
            switch error {
            case .notEnough:
                title = "fee_settings.errors.insufficient_balance".localized
                text = "fee_settings.errors.insufficient_balance.info".localized(feeToken.coin.code)

            case let .dust(dustAmount):
                title = "send.amount_error.minimum_amount.title".localized
                text = "send.amount_error.minimum_amount.description".localized("\(dustAmount) satoshis")

            default:
                title = "Send Info error"
                text = "Send Info error description"
            }
        } else {
            title = "alert.error".localized
            text = transactionError.convertedError.smartDescription
        }

        return CautionNew(title: title, text: text, type: .error)
    }
}
