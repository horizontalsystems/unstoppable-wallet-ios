import Foundation
import MarketKit
import stellarsdk
import WalletCore

class WCStellarData {
    let xdr: String
    let transaction: stellarsdk.Transaction
    let sourceAccountId: String
    let summary: WCStellarTransactionSummary

    init(xdr: String, transaction: stellarsdk.Transaction, sourceAccountId: String) {
        self.xdr = xdr
        self.transaction = transaction
        self.sourceAccountId = sourceAccountId
        summary = WCStellarTransactionSummary(transaction: transaction)
    }

    var baseSections: [SendDataSection] {
        var transactionFields = summary.operations.flatMap { operation in
            [SendField.simpleValue(title: String(localized: "send.confirmation.operation", bundle: .module), value: Self.title(key: operation.title))] + operation.fields.map(Self.sendField)
        }
        transactionFields += summary.memoFields.map(Self.sendField)
        transactionFields.append(.hex(title: String(localized: "send.confirmation.transaction_xdr", bundle: .module), value: xdr))

        let accountFields = [SendField.simpleValue(title: WCNamespace.stellar.capitalized, value: Self.shortened(accountId: sourceAccountId))]

        return [SendDataSection(transactionFields), SendDataSection(accountFields, isMain: false)]
    }

    var summaryCautions: [CautionNew] {
        summary.warnings.map { warning in
            switch warning {
            case .accountPermissions:
                return CautionNew(title: String(localized: "wallet_connect.stellar.permissions.title", bundle: .module), text: String(localized: "wallet_connect.stellar.permissions.description", bundle: .module), type: .error)
            case .unknownOperations:
                return CautionNew(title: String(localized: "wallet_connect.stellar.unknown.title", bundle: .module), text: String(localized: "wallet_connect.stellar.unknown.description", bundle: .module), type: .warning)
            }
        }
    }

    /// The core's address shortening for a Stellar account id, which is longer than 9 characters and starts with
    /// none of the prefixes the core keeps whole.
    private static func shortened(accountId: String) -> String {
        String(accountId.prefix(4)) + "..." + String(accountId.suffix(4))
    }

    /// The Stellar labels are the package's; the generic ones (recipient, memo) are the app's.
    private static func title(key: String) -> String {
        key.hasPrefix("wallet_connect.stellar.") ? String(localized: String.LocalizationValue(key), bundle: .module) : key.localized
    }

    private static func sendField(_ field: WCStellarTransactionSummary.Field) -> SendField {
        switch field.style {
        case .text: return .simpleValue(title: title(key: field.titleKey), value: field.value)
        case .address: return .recipient(title: title(key: field.titleKey), value: field.value, copyable: true, blockchainType: .stellar)
        case .hex: return .hex(title: title(key: field.titleKey), value: field.value)
        }
    }
}

class WCStellarSignData: WCStellarData, ISendData {
    var feeData: FeeData? {
        nil
    }

    var canSend: Bool {
        true
    }

    var rateCoins: [Coin] {
        []
    }

    func cautions(baseToken _: Token, currency _: Currency, rates _: [String: Decimal]) -> [CautionNew] {
        summaryCautions
    }

    func sections(baseToken _: Token, currency _: Currency, rates _: [String: Decimal]) -> [SendDataSection] {
        baseSections
    }
}

class WCStellarSubmitData: WCStellarData, ISendData {
    private let token: Token
    private let fee: Decimal?
    private let transactionError: Error?

    init(token: Token, xdr: String, transaction: stellarsdk.Transaction, sourceAccountId: String, fee: Decimal?, transactionError: Error?) {
        self.token = token
        self.fee = fee
        self.transactionError = transactionError
        super.init(xdr: xdr, transaction: transaction, sourceAccountId: sourceAccountId)
    }

    var feeData: FeeData? {
        nil
    }

    var canSend: Bool {
        transactionError == nil
    }

    var rateCoins: [Coin] {
        [token.coin]
    }

    func cautions(baseToken: Token, currency _: Currency, rates _: [String: Decimal]) -> [CautionNew] {
        summaryCautions + transactionCautions(baseToken: baseToken)
    }

    private func transactionCautions(baseToken: Token) -> [CautionNew] {
        guard let transactionError else {
            return []
        }

        if case let WCStellarSendHandler.TransactionError.insufficientBalance(balance) = transactionError {
            let balanceString = AppValue(token: baseToken, value: balance).formattedShort() ?? ""
            return [CautionNew(
                title: "fee_settings.errors.insufficient_balance".localized,
                text: "fee_settings.errors.insufficient_balance.info".localized(balanceString),
                type: .error
            )]
        }

        if case WCStellarSendHandler.TransactionError.noTrustline = transactionError {
            return [CautionNew(
                title: String(localized: "send.stellar.no_trustline.title", bundle: .module),
                text: String(localized: "send.stellar.no_trustline.description", bundle: .module),
                type: .error
            )]
        }

        return [CautionNew(title: "ethereum_transaction.error.title".localized, text: transactionError.convertedError.smartDescription, type: .error)]
    }

    func feeFields(baseToken: Token, currency: Currency, rates: [String: Decimal]) -> [SendField] {
        guard let fee else {
            return []
        }
        return [
            .value(
                title: ComponentInformedTitle("send.confirmation.fee".localized, info: .fee),
                appValue: AppValue(token: baseToken, value: fee),
                currencyValue: rates[baseToken.coin.uid].map { CurrencyValue(currency: currency, value: fee * $0) },
                formatFull: true
            ),
        ]
    }

    func sections(baseToken _: Token, currency _: Currency, rates _: [String: Decimal]) -> [SendDataSection] {
        baseSections
    }
}
