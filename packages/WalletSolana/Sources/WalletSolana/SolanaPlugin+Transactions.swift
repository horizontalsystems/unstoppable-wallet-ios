import WalletCore

/// `signedByAccount` marks only a payment to a known other address: the one record the spam cache took as the
/// account's own send before the summary. A payment to itself or to an unreported recipient, and the rest, are
/// scored like any other record.
extension SolanaPlugin: TransactionPresentationCapability {
    public func summary(record: TransactionRecord) -> TransactionSummary? {
        switch record {
        case let record as SolanaIncomingTransactionRecord:
            // someone else paid the fee: none is shown
            return TransactionSummary(kind: .incomingTransfer(value: record.value, from: record.from), fee: nil, signedByAccount: false, notProcessed: false)

        case let record as SolanaOutgoingTransactionRecord:
            return TransactionSummary(
                kind: .outgoingTransfer(value: record.value, to: record.to, sentToSelf: record.sentToSelf),
                fee: record.fee,
                signedByAccount: !record.sentToSelf && record.to != nil,
                notProcessed: false
            )

        case let record as SolanaSwapTransactionRecord:
            return TransactionSummary(
                kind: .swap(exchange: record.exchangeName, valueIn: record.valueIn, valueOut: record.valueOut),
                fee: record.fee,
                signedByAccount: false,
                notProcessed: false
            )

        case let record as SolanaUnknownTransactionRecord:
            // the fee is not shown, as before the summary
            return TransactionSummary(
                kind: .unknown(incoming: record.incomingTransfers.map(Self.transfer), outgoing: record.outgoingTransfers.map(Self.transfer)),
                fee: nil,
                signedByAccount: false,
                notProcessed: false
            )

        default:
            return nil
        }
    }

    private static func transfer(_ transfer: SolanaTransactionRecord.Transfer) -> TransactionSummary.Transfer {
        TransactionSummary.Transfer(address: transfer.address, value: transfer.value)
    }
}
