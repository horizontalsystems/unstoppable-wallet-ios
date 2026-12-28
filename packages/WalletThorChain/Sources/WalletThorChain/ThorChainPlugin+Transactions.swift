import Foundation
import WalletCore

extension ThorChainPlugin: TransactionPresentationCapability {
    /// A receipt shows no fee (the sender paid it); a send and any other action show the fee in RUNE or CACAO. A
    /// non-empty memo follows in a section of its own. The spam cache takes no address from a THORChain transaction.
    public func summary(record: TransactionRecord) -> TransactionSummary? {
        guard let record = record as? ThorChainTransactionRecord else {
            return nil
        }

        var memo = record.transaction.memo.flatMap { $0.isEmpty ? nil : $0 }
        let kind: TransactionSummary.Kind
        let fee: AppValue?
        var completedSubtitle: String?

        switch record {
        case let record as ThorChainIncomingTransactionRecord:
            kind = .incomingTransfer(value: record.value, from: record.from)
            fee = nil
        case let record as ThorChainOutgoingTransactionRecord:
            kind = .outgoingTransfer(value: record.value, to: record.to, sentToSelf: record.sentToSelf)
            fee = record.fee
            if record.whitelistRequest {
                completedSubtitle = String(localized: "thorchain.transaction.whitelist_request", bundle: .module)
            }
        case let record as ThorChainBondTransactionRecord:
            kind = .bond(
                value: record.value,
                direction: record.action == .bond ? .bond : .unbond,
                texts: record.action.transactionTexts,
                node: record.nodeAddress,
                recipient: record.recipient,
                memo: memo
            )
            fee = record.fee
            // shown with the action's own rows
            memo = nil
        default:
            kind = .chainAction(
                title: record.transaction.type.capitalized,
                subtitleValue: memo.map { .custom($0) } ?? .unparsedTransaction
            )
            fee = record.fee
        }

        return TransactionSummary(
            kind: kind,
            fee: fee,
            signedByAccount: false,
            notProcessed: false,
            spamAddresses: TransactionSummary.SpamAddresses(outgoing: nil, counterparties: []),
            memoSection: memo,
            completedSubtitle: completedSubtitle
        )
    }
}
