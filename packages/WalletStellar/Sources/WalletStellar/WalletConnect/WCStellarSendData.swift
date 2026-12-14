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
            [SendField.simpleValue(title: String(localized: "send.confirmation.operation", bundle: .module), value: Self.packageText(key: operation.title))] + operation.fields.map(Self.sendField)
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

    /// The Stellar labels are the package's; the generic ones (recipient, memo) are the host's.
    private static func title(_ title: WCStellarTransactionSummary.Field.Title) -> SendFieldTitle {
        switch title {
        case .to: return .to
        case .memo: return .memo
        case let .package(key): return .custom(packageText(key: key))
        }
    }

    /// The package's text of a `wallet_connect.stellar.` key. Any other text is shown as it is: the only one is the
    /// type name that titles an operation the summary does not know. A hex field is always the package's: a memo hash,
    /// or a signer key or payload. A hex field titled `.to` or `.memo` would fall back to a plain value row; the summary
    /// never builds one.
    private static func packageText(key: String) -> String {
        key.hasPrefix("wallet_connect.stellar.") ? String(localized: String.LocalizationValue(key), bundle: .module) : key
    }

    private static func sendField(_ field: WCStellarTransactionSummary.Field) -> SendField {
        switch (field.style, field.title) {
        case let (.hex, .package(key)): return .hex(title: packageText(key: key), value: field.value)
        case (.address, _): return .recipient(title: title(field.title), value: field.value, copyable: true, blockchainType: .stellar)
        case (.text, _), (.hex, _): return .simpleValue(title: title(field.title), value: field.value)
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
            return [CautionNew(.insufficientFeeBalance(balanceString))]
        }

        if case WCStellarSendHandler.TransactionError.noTrustline = transactionError {
            return [CautionNew(.custom(
                title: String(localized: "send.stellar.no_trustline.title", bundle: .module),
                text: String(localized: "send.stellar.no_trustline.description", bundle: .module),
                type: .error
            ))]
        }

        return [CautionNew(.error(transactionError.convertedError.smartDescription))]
    }

    func feeFields(baseToken: Token, currency: Currency, rates: [String: Decimal]) -> [SendField] {
        guard let fee else {
            return []
        }
        return [
            .value(
                title: .fee,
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
