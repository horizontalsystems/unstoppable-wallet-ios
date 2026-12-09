import Foundation
import MarketKit
import WalletCore

class ZcashTransactionRecord: TransactionRecord {
    let fee: AppValue?
    let memo: String?
    let showRawTransaction: Bool

    init(source: TransactionSource, uid: String, transactionHash: String, transactionIndex: Int, blockHeight: Int?, confirmationsThreshold: Int?, date: Date, fee: AppValue?, failed: Bool,
         showRawTransaction: Bool, memo: String?)
    {
        self.fee = fee
        self.memo = memo
        self.showRawTransaction = showRawTransaction

        super.init(
            source: source,
            uid: uid,
            transactionHash: transactionHash,
            transactionIndex: transactionIndex,
            blockHeight: blockHeight,
            confirmationsThreshold: confirmationsThreshold,
            date: date,
            failed: failed,
            paginationRaw: uid
        )
    }
}
