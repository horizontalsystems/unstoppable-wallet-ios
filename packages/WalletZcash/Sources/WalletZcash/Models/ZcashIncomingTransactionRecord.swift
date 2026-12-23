import Foundation
import MarketKit
import WalletCore

class ZcashIncomingTransactionRecord: ZcashTransactionRecord {
    let value: AppValue
    let from: String?
    let to: String?
    /// The kind of the account's address the payment arrived at
    let receivedAt: ZcashReceiveAddressType?

    init(token: Token, source: TransactionSource, uid: String, transactionHash: String, transactionIndex: Int, blockHeight: Int?, confirmationsThreshold: Int?, date: Date, fee: Decimal?, failed: Bool,
         showRawTransaction: Bool, amount: Decimal, from: String?, to: String?, receivedAt: ZcashReceiveAddressType? = nil, memo: String?)
    {
        value = AppValue(token: token, value: amount)
        self.from = from
        self.to = to
        self.receivedAt = receivedAt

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
