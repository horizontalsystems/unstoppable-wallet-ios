import WalletCore

extension BitcoinPlugin: TransactionPresentationCapability {
    /// One transfer per record. The info screen shows the fee of a sent transfer only. The time lock is the record's own
    /// (`TransactionRecord.lockState(lastBlockTimestamp:)`).
    public func summary(record: TransactionRecord) -> TransactionSummary? {
        switch record {
        case let record as BitcoinIncomingTransactionRecord:
            return TransactionSummary(
                kind: .paymentReceived(value: record.value, from: record.from, to: record.to, memo: record.memo),
                fee: nil,
                // not consulted, as `spamAddresses` is set
                signedByAccount: false,
                notProcessed: false,
                // the spam cache takes no address from a Bitcoin transaction
                spamAddresses: TransactionSummary.SpamAddresses(outgoing: nil, counterparties: []),
                showsRawTransaction: record.showRawTransaction,
                conflictingHash: record.conflictingHash
            )

        case let record as BitcoinOutgoingTransactionRecord:
            return TransactionSummary(
                kind: .paymentSent(value: record.value, to: record.to, sentToSelf: record.sentToSelf, memo: record.memo),
                fee: record.fee,
                // not consulted, as `spamAddresses` is set
                signedByAccount: true,
                notProcessed: false,
                spamAddresses: TransactionSummary.SpamAddresses(outgoing: nil, counterparties: []),
                showsRawTransaction: record.showRawTransaction,
                conflictingHash: record.conflictingHash,
                showsResendOptions: record.replaceable
            )

        default:
            return nil
        }
    }
}
