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
}
