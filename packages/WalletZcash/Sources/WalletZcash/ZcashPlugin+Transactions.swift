import WalletCore

extension ZcashPlugin: TransactionPresentationCapability {
    /// One move per record. A received payment shows no fee, as before the summary; Zcash feeds the spam cache nothing.
    public func summary(record: TransactionRecord) -> TransactionSummary? {
        switch record {
        case let record as ZcashIncomingTransactionRecord:
            return TransactionSummary(
                kind: .paymentReceived(value: record.value, from: record.from, to: record.to, memo: record.memo),
                fee: nil,
                // not consulted, as `spamAddresses` is set
                signedByAccount: false,
                notProcessed: false,
                spamAddresses: Self.noSpamAddresses,
                showsRawTransaction: record.showRawTransaction,
                receivedAt: record.receivedAt?.title
            )

        case let record as ZcashOutgoingTransactionRecord:
            return TransactionSummary(
                kind: .paymentSent(value: record.value, to: record.to, sentToSelf: record.sentToSelf, memo: record.memo),
                fee: record.fee,
                // not consulted, as `spamAddresses` is set
                signedByAccount: true,
                notProcessed: false,
                spamAddresses: Self.noSpamAddresses,
                showsRawTransaction: record.showRawTransaction
            )

        case let record as ZcashShieldingTransactionRecord:
            return TransactionSummary(
                kind: .shielding(value: record.value, direction: record.direction, memo: record.memo),
                fee: record.fee,
                // not consulted, as `spamAddresses` is set
                signedByAccount: true,
                notProcessed: false,
                spamAddresses: Self.noSpamAddresses,
                showsRawTransaction: record.showRawTransaction
            )

        default:
            return nil
        }
    }

    /// Resend for a failed send to one address, with four times the marginal fee.
    public func transactionActions(record: TransactionRecord, adapter: ITransactionsAdapter?) -> [TransactionAction] {
        guard let record = record as? ZcashOutgoingTransactionRecord, record.isResendable, let adapter = adapter as? ZcashAdapter else {
            return []
        }

        return [
            TransactionAction(title: "button.resend".localized, icon: "arrow_m_up") { onSent in
                try ZcashResendModule.present(adapter: adapter, transactionRecord: record, onSuccess: onSent)
            },
        ]
    }

    private static let noSpamAddresses = TransactionSummary.SpamAddresses(outgoing: nil, counterparties: [])
}
