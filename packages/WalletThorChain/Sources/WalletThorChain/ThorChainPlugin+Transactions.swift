import Foundation
import WalletCore

extension ThorChainPlugin: TransactionPresentationCapability {
    /// A receipt shows no fee (the sender paid it); a send and any other action show the fee in RUNE or CACAO. A
    /// non-empty memo follows in a section of its own. The spam cache takes no address from a THORChain transaction.
    public func summary(record: TransactionRecord) -> TransactionSummary? {
        guard let record = record as? ThorChainTransactionRecord else {
            return nil
        }

        let memo = record.transaction.memo.flatMap { $0.isEmpty ? nil : $0 }
        let kind: TransactionSummary.Kind
        let fee: AppValue?

        switch record {
        case let record as ThorChainIncomingTransactionRecord:
            kind = .incomingTransfer(value: record.value, from: record.from)
            fee = nil
        case let record as ThorChainOutgoingTransactionRecord:
            kind = .outgoingTransfer(value: record.value, to: record.to, sentToSelf: record.sentToSelf)
            fee = record.fee
        default:
            kind = .chainAction(
                title: record.transaction.type.capitalized,
                subtitle: memo ?? "transactions.unknown_transaction.description".localized()
            )
            fee = record.fee
        }

        return TransactionSummary(
            kind: kind,
            fee: fee,
            signedByAccount: false,
            notProcessed: false,
            spamAddresses: TransactionSummary.SpamAddresses(outgoing: nil, counterparties: []),
            memoSection: memo
        )
    }
}
