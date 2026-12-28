import Foundation
import MarketKit
import ThorChainKit
import WalletCore

final class ThorChainBondSendData: ISendData {
    private static let runebondName = "RUNEBond"

    private let token: Token
    private let kind: ThorChainBondSendPayload.Kind
    let quote: ThorChainKit.SendQuote?
    private let transactionError: Error?

    init(token: Token, kind: ThorChainBondSendPayload.Kind, quote: ThorChainKit.SendQuote?, transactionError: Error?) {
        self.token = token
        self.kind = kind
        self.quote = quote
        self.transactionError = transactionError
    }

    var feeData: FeeData? {
        nil
    }

    var rateCoins: [Coin] {
        [token.coin]
    }

    var customSendButtonTitle: String? {
        switch kind {
        case .bond: return ThorChainBondAction.bond.title
        case .unbond: return ThorChainBondAction.unbond.title
        case .whitelistRequest: return String(localized: "thorchain.bond.request.send", bundle: .module)
        }
    }

    var canSend: Bool {
        quote != nil && transactionError == nil
    }

    func cautions(baseToken: Token, currency _: Currency, rates _: [String: Decimal]) -> [CautionNew] {
        transactionError.map { [ThorChainSendHelper.caution($0, feeToken: baseToken)] } ?? []
    }

    func sections(baseToken: Token, currency: Currency, rates: [String: Decimal]) -> [SendDataSection] {
        guard let quote, let fee = Decimal(bigUInt: quote.nativeFee, decimals: baseToken.decimals) else {
            return []
        }

        func currencyValue(_ amount: Decimal) -> CurrencyValue? {
            rates[token.coin.uid].map { CurrencyValue(currency: currency, value: $0 * amount) }
        }

        let amount: Decimal
        let recipientTitle: String
        let recipient: String
        var detailsFields = [SendField]()

        switch kind {
        case let .bond(nodeAddress, bondAmount):
            amount = bondAmount
            recipientTitle = String(localized: "thorchain.bond.node", bundle: .module)
            recipient = nodeAddress
        case let .unbond(nodeAddress, bondAmount, shownBond):
            amount = bondAmount
            recipientTitle = String(localized: "thorchain.bond.node", bundle: .module)
            recipient = nodeAddress

            if shownBond != nil {
                // zero is signed, not the amount above: what is returned includes rewards added after the last check
                detailsFields.append(.note(iconName: nil, title: String(localized: "thorchain.bond.unbond_entire", bundle: .module)))
            }
        case let .whitelistRequest(_, memo, cost):
            amount = cost
            recipientTitle = Self.runebondName
            recipient = RunebondConfig.address
            // in full: the memo is the request, and what the operator will read
            detailsFields.append(.simpleValue(title: .memo, value: memo))
        }

        detailsFields.append(
            .fee(
                title: .networkFee,
                amountData: AmountData(appValue: AppValue(token: baseToken, value: fee), currencyValue: currencyValue(fee)),
                identifier: TestTags.confirmNetworkFee
            )
        )

        return [
            .init([
                .amount(
                    token: token,
                    appValueType: .regular(appValue: AppValue(token: token, value: amount)),
                    currencyValue: currencyValue(amount),
                    identifier: TestTags.confirmAmount
                ),
                .address(value: recipient, title: recipientTitle, blockchainType: token.blockchainType, identifier: TestTags.confirmRecipient),
            ], isFlow: true),
            .init(detailsFields, isMain: false),
        ]
    }
}
