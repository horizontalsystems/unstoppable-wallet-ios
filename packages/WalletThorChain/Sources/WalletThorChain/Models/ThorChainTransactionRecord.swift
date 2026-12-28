import Foundation
import MarketKit
import ThorChainKit
import WalletCore

class ThorChainTransactionRecord: TransactionRecord {
    let transaction: ThorChainKit.Transaction
    let fee: AppValue?

    /// One Midgard action can produce several records — one per user-side asset — so the
    /// hash alone is not a unique identity and callers pass an asset-qualified uid.
    init(source: TransactionSource, transaction: ThorChainKit.Transaction, baseToken: Token, uid: String? = nil) {
        self.transaction = transaction

        if let feeAmount = transaction.fee {
            let feeDecimal = Decimal(sign: .plus, exponent: -baseToken.decimals, significand: Decimal(string: String(feeAmount)) ?? 0)
            fee = AppValue(token: baseToken, value: feeDecimal)
        } else {
            fee = nil
        }

        super.init(
            source: source,
            uid: uid ?? transaction.transactionId.hash,
            transactionHash: transaction.transactionId.hash,
            transactionIndex: 0,
            blockHeight: transaction.isPending ? nil : Int(exactly: transaction.blockHeight),
            confirmationsThreshold: nil,
            date: transaction.timestamp,
            failed: Self.isFailed(transaction),
            paginationRaw: transaction.transactionId.hash
        )
    }

    /// Midgard reports a transaction that was included but failed to execute as a `failed`
    /// action whose status is still `success`; the `failed` status is set only by the kit for
    /// a send the node rejected.
    static func isFailed(_ transaction: ThorChainKit.Transaction) -> Bool {
        transaction.status.caseInsensitiveCompare("failed") == .orderedSame
            || transaction.type.caseInsensitiveCompare("failed") == .orderedSame
    }

    override func status(lastBlockHeight _: Int?) -> TransactionStatus {
        if Self.isFailed(transaction) {
            return .failed
        }

        switch transaction.status.lowercased() {
        case "success", "refund": return .completed
        case "failed": return .failed
        default: return .pending
        }
    }
}

class ThorChainIncomingTransactionRecord: ThorChainTransactionRecord, TransferEventsProvider {
    let from: String?
    let value: AppValue

    init(source: TransactionSource, transaction: ThorChainKit.Transaction, baseToken: Token, uid: String, from: String?, value: AppValue) {
        self.from = from
        self.value = value

        super.init(source: source, transaction: transaction, baseToken: baseToken, uid: uid)
    }

    override var mainValue: AppValue? {
        value
    }

    var transferEvents: TransferEvents {
        .init(incoming: [.init(address: from ?? "", value: value)])
    }
}

class ThorChainOutgoingTransactionRecord: ThorChainTransactionRecord {
    let to: String?
    let value: AppValue
    let sentToSelf: Bool
    /// A payment to RUNEBond asking a node operator to add this account as a bond provider.
    let whitelistRequest: Bool

    init(source: TransactionSource, transaction: ThorChainKit.Transaction, baseToken: Token, uid: String, to: String?, value: AppValue, sentToSelf: Bool, whitelistRequest: Bool = false) {
        self.to = to
        self.value = value
        self.sentToSelf = sentToSelf
        self.whitelistRequest = whitelistRequest

        super.init(source: source, transaction: transaction, baseToken: baseToken, uid: uid)
    }

    override var mainValue: AppValue? {
        value
    }
}

/// RUNE bonded to a node, or returned from it.
final class ThorChainBondTransactionRecord: ThorChainTransactionRecord {
    let action: ThorChainBondAction
    let nodeAddress: String
    /// Negative for a bond, as for a send.
    let value: AppValue
    /// The provider an operator unbonded, when it is not this account: the RUNE went to that address.
    let recipient: String?

    init(source: TransactionSource, transaction: ThorChainKit.Transaction, baseToken: Token, uid: String, action: ThorChainBondAction, nodeAddress: String, value: AppValue, recipient: String?) {
        self.action = action
        self.nodeAddress = nodeAddress
        self.value = value
        self.recipient = recipient

        super.init(source: source, transaction: transaction, baseToken: baseToken, uid: uid)
    }

    override var mainValue: AppValue? {
        value
    }
}
