import WalletCore

extension XrpPlugin: TransactionPresentationCapability {
    public func summary(record: TransactionRecord) -> TransactionSummary? {
        guard let record = record as? XrpTransactionRecord else {
            return nil
        }

        let kind: TransactionSummary.Kind
        switch record.type {
        case let .send(value, to, sentToSelf):
            kind = .send(value: value, to: to, sentToSelf: sentToSelf, memo: record.memo)
        case let .receive(value, from):
            kind = .receive(value: value, from: from, memo: record.memo)
        case let .trustSet(value, issuer):
            kind = .trustLine(value: value, issuer: issuer, title: String(localized: "transactions.trust_set", bundle: .module), memo: record.memo)
        case let .unsupported(type):
            kind = .unsupported(type: type, chainTitle: String(localized: "transactions.xrp_transaction.title", bundle: .module), memo: record.memo)
        }

        // only a payment to someone else is the account's own send for the spam cache, as it was before the
        // summary: a payment to itself, a trust line and the rest are scored like any received record
        let ownSend: Bool
        if case let .send(_, _, sentToSelf) = record.type {
            ownSend = !sentToSelf
        } else {
            ownSend = false
        }

        return TransactionSummary(
            kind: kind,
            fee: record.fee,
            signedByAccount: ownSend,
            notProcessed: false,
            // the tag is the counterparty's crediting id, shown next to the memo as on Android
            extraFields: record.destinationTag.map { [TransactionSummary.Field(title: "send.xrp.destination_tag".localized, value: String($0))] } ?? []
        )
    }
}
