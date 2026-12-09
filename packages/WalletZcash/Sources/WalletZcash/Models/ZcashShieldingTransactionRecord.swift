import Foundation
import MarketKit
import WalletCore

class ZcashShieldingTransactionRecord: ZcashTransactionRecord {
    let value: AppValue
    let direction: TransactionSummary.ShieldingDirection

    init(token: Token, source: TransactionSource, uid: String, transactionHash: String, transactionIndex: Int, blockHeight: Int?, confirmationsThreshold: Int?, date: Date, fee: Decimal?, failed: Bool,
         showRawTransaction: Bool, amount: Decimal, direction: TransactionSummary.ShieldingDirection, memo: String?)
    {
        value = AppValue(token: token, value: Decimal(sign: .plus, exponent: amount.exponent, significand: amount.significand))
        self.direction = direction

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

extension TransactionSummary.ShieldingDirection {
    init(direction: ZcashTransactionWrapper.Direction) {
        switch direction {
        case .shield: self = .shield
        case .unshield: self = .unshield
        }
    }
}
