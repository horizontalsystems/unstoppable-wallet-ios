import WalletCore

extension StellarPlugin: TransactionPresentationCapability {
    /// One record per transaction: its primary action is `kind`, the list row; the rest follow on the info screen,
    /// and only the primary action carries the transaction's memo.
    public func summary(record: TransactionRecord) -> TransactionSummary? {
        guard let record = record as? StellarTransactionRecord else {
            return nil
        }

        let spamAddresses = Self.spamAddresses(record: record)

        return TransactionSummary(
            kind: Self.kind(type: record.type, memo: record.operation.memo),
            // the fee is shown whoever paid it, as before the summary
            fee: record.fee,
            // the record does not know the account's own id; not consulted, as `spamAddresses` is set
            signedByAccount: false,
            notProcessed: false,
            additionalKinds: record.additionalActions.map { Self.kind(type: $0, memo: nil) },
            spamAddresses: spamAddresses
        )
    }

    private static func kind(type: StellarTransactionRecord.`Type`, memo: String?) -> TransactionSummary.Kind {
        switch type {
        case let .accountCreated(startingBalance, funder):
            return .accountCreation(value: startingBalance, counterparty: funder, incoming: true, title: String(localized: "transactions.account_created", bundle: .module), memo: memo)
        case let .accountFunded(startingBalance, account):
            return .accountCreation(value: startingBalance, counterparty: account, incoming: false, title: String(localized: "transactions.account_created", bundle: .module), memo: memo)
        case let .sendPayment(value, to, sentToSelf):
            return .send(value: value, to: to, sentToSelf: sentToSelf, memo: memo)
        case let .receivePayment(value, from):
            return .receive(value: value, from: from, memo: memo)
        case let .swap(valueIn, valueOut):
            return .settledSwap(valueIn: valueIn, valueOut: valueOut, memo: memo)
        case let .changeTrust(value, _, _, _):
            return .trustLimit(value: value, title: String(localized: "transactions.change_trust", bundle: .module), amountTitle: "Change Trust", memo: memo)
        case let .unsupported(type):
            return .unsupported(type: type, chainTitle: String(localized: "transactions.stellar_transaction.title", bundle: .module), memo: memo, typeTitle: "Operation")
        }
    }

    /// The spam cache's rule for Stellar, kept from before the summary: every action of the transaction counts. A
    /// payment or an account funding is the account's own send; a contract call is too, but gives no address.
    private static func spamAddresses(record: StellarTransactionRecord) -> TransactionSummary.SpamAddresses {
        let actions = [record.type] + record.additionalActions

        let recipients = actions.compactMap { action -> String? in
            switch action {
            case let .sendPayment(_, to, _): return to
            case let .accountFunded(_, account): return account
            default: return nil
            }
        }

        let outgoing: [String]? = recipients.isEmpty ? nil : (record.isContractCall ? [] : recipients)

        let counterparties = record.isContractCall ? [] : actions.compactMap { action -> String? in
            switch action {
            case let .receivePayment(_, from): return from
            case let .accountCreated(_, funder): return funder
            default: return nil
            }
        }

        return TransactionSummary.SpamAddresses(outgoing: outgoing, counterparties: counterparties)
    }
}
