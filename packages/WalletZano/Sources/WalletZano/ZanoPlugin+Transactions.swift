import WalletCore

extension ZanoPlugin: TransactionPresentationCapability {
    /// One transfer per record. The info screen shows the fee of a sent transfer only, as the kit reports a fee for
    /// received ones too.
    public func summary(record: TransactionRecord) -> TransactionSummary? {
        switch record {
        case let record as ZanoIncomingTransactionRecord:
            return TransactionSummary(
                kind: .paymentReceived(value: record.value, from: record.from, to: record.to, memo: record.memo),
                fee: nil,
                // not consulted, as `spamAddresses` is set
                signedByAccount: false,
                notProcessed: false,
                // the spam cache takes no address from a Zano transaction, as before the summary
                spamAddresses: TransactionSummary.SpamAddresses(outgoing: nil, counterparties: [])
            )

        case let record as ZanoOutgoingTransactionRecord:
            return TransactionSummary(
                kind: .paymentSent(value: record.value, to: record.to, sentToSelf: record.sentToSelf, memo: record.memo),
                fee: record.fee,
                // not consulted, as `spamAddresses` is set
                signedByAccount: true,
                notProcessed: false,
                spamAddresses: TransactionSummary.SpamAddresses(outgoing: nil, counterparties: [])
            )

        default:
            return nil
        }
    }
}
