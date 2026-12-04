import WalletCore

extension MoneroPlugin: TransactionPresentationCapability {
    /// One transfer per record. The info screen shows the fee and the memo of a sent transfer only, as the kit reports a
    /// fee for received ones too, and the transaction's secret key after its memo.
    public func summary(record: TransactionRecord) -> TransactionSummary? {
        switch record {
        case let record as MoneroIncomingTransactionRecord:
            return TransactionSummary(
                kind: .paymentReceived(value: record.value, from: record.from, to: record.to, memo: nil),
                fee: nil,
                // not consulted, as `spamAddresses` is set
                signedByAccount: false,
                notProcessed: false,
                // the spam cache takes no address from a Monero transaction, as before the summary
                spamAddresses: TransactionSummary.SpamAddresses(outgoing: nil, counterparties: [])
            )

        case let record as MoneroOutgoingTransactionRecord:
            return TransactionSummary(
                kind: .paymentSent(value: record.value, to: record.to, sentToSelf: record.sentToSelf, memo: record.memo),
                fee: record.fee,
                // not consulted, as `spamAddresses` is set
                signedByAccount: true,
                notProcessed: false,
                copyableFields: record.txSecretKey.map { [TransactionSummary.Field(title: String(localized: "tx_info.tx_secret_key", bundle: .module), value: $0)] } ?? [],
                spamAddresses: TransactionSummary.SpamAddresses(outgoing: nil, counterparties: [])
            )

        default:
            return nil
        }
    }
}
