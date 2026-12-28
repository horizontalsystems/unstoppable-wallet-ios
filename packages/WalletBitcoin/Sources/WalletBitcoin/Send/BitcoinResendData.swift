import BitcoinCore
import Foundation
import MarketKit
import WalletCore

struct BitcoinResendData: ISendData {
    let record: BitcoinOutgoingTransactionRecord
    let type: ResendTransactionType
    var recommendedFee: Int?
    var replacement: ReplacementTransaction?
    var transactionError: Error?

    var feeData: FeeData? {
        nil
    }

    var canSend: Bool {
        transactionError == nil && replacement != nil
    }

    var rateCoins: [Coin] {
        record.value.coin.map { [$0] } ?? []
    }

    var customSendButtonTitle: String? {
        type == .speedUp
            ? String(localized: "send.confirmation.slide_to_resend", bundle: .module)
            : String(localized: "send.confirmation.slide_to_cancel", bundle: .module)
    }

    var replacedTransactionCount: Int {
        replacement?.replacedTransactionHashes.count ?? 0
    }

    func cautions(baseToken: Token, currency _: Currency, rates _: [String: Decimal]) -> [CautionNew] {
        if let transactionError {
            return [UtxoSendHelper.caution(transactionError: transactionError, feeToken: baseToken)]
        }
        if let recommendedFee, let fee = record.fee?.value, canSend,
           fee < Decimal(recommendedFee) / pow(10, baseToken.decimals)
        {
            return [.init(title: String(localized: "fee_settings.warning.risk_of_getting_stuck", bundle: .module),
                          text: String(localized: "fee_settings.warning.risk_of_getting_stuck.info", bundle: .module), type: .warning)]
        }
        return []
    }

    func sections(baseToken: Token, currency: Currency, rates: [String: Decimal]) -> [SendDataSection] {
        let amount = abs(record.value.value)
        let amountFields: [SendField] = [
            SendField(SimpleValueField(
                icon: .outgoing,
                title: ComponentText(text: String(localized: "send.confirmation.you_send", bundle: .module), colorStyle: .primary),
                value: ComponentText(text: baseToken.coin.name, colorStyle: .secondary), isPrimary: true
            )),
            .amount(token: baseToken, appValueType: .regular(appValue: AppValue(token: baseToken, value: amount)),
                    currencyValue: rates[baseToken.coin.uid].map { CurrencyValue(currency: currency, value: $0 * amount) }),
        ]
        var fields = [SendField]()
        if let address = record.to {
            fields.append(.recipient(title: record.sentToSelf ? .custom(String(localized: "send.confirmation.own", bundle: .module)) : .to,
                                     value: address, copyable: true, blockchainType: baseToken.blockchainType))
        }
        if let memo = record.memo {
            fields.append(.simpleValue(title: .memo, value: memo))
        }
        if let lockInfo = record.lockInfo {
            fields.append(.simpleValue(icon: .lock, title: String(localized: "send.confirmation.time_lock", bundle: .module),
                                       value: BitcoinLockTimeInterval(lockInfo.lockTimeInterval).title))
        }
        fields.append(.simpleValue(title: String(localized: "send.confirmation.replaced_transactions", bundle: .module), value: "\(replacedTransactionCount)"))
        let fee = canSend ? record.fee?.value : nil
        let feeField = SendField.fee(
            title: .networkFee,
            amountData: UtxoSendHelper.amountData(fee: fee, feeToken: baseToken, currency: currency, feeTokenRate: rates[baseToken.coin.uid])
        )
        return [
            .init(amountFields, isFlow: true),
            .init(fields, isMain: false),
            .init([feeField], isMain: false),
        ]
    }
}
