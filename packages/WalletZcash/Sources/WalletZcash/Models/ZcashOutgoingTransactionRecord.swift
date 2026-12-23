import Foundation
import MarketKit
import WalletCore
import ZODLSwiftWalletSDK

class ZcashOutgoingTransactionRecord: ZcashTransactionRecord {
    let value: AppValue
    let to: String?
    let recipients: [TransactionRecipient]
    let isShielding: Bool
    /// Paid to one of the account's own addresses
    let sentToSelf: Bool

    var isResendable: Bool {
        guard failed, !isShielding, to != nil else {
            return false
        }

        return recipients.filter(\.hasAddress).count == 1
    }

    init(token: Token, source: TransactionSource, uid: String, transactionHash: String, transactionIndex: Int, blockHeight: Int?, confirmationsThreshold: Int?, date: Date, fee: Decimal?, failed: Bool,
         showRawTransaction: Bool, amount: Decimal, to: String?, memo: String?, recipients: [TransactionRecipient], isShielding: Bool, sentToSelf: Bool = false)
    {
        value = AppValue(token: token, value: Decimal(sign: .minus, exponent: amount.exponent, significand: amount.significand))
        self.to = to
        self.recipients = recipients
        self.isShielding = isShielding
        self.sentToSelf = sentToSelf

        super.init(
            source: source,
            uid: uid,
            transactionHash: transactionHash,
            transactionIndex: transactionIndex,
            blockHeight: blockHeight,
            confirmationsThreshold: confirmationsThreshold,
            date: date,
            fee: fee.flatMap { AppValue(token: token, value: $0) },
            failed: failed,
            showRawTransaction: showRawTransaction,
            memo: memo
        )
    }

    override var mainValue: AppValue? {
        value
    }
}
