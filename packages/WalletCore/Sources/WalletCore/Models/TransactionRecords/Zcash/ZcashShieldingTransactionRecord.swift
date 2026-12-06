#if canImport(ZODLSwiftWalletSDK) // iOS-only library: no Mac Catalyst build
import Foundation
import MarketKit
import ZODLSwiftWalletSDK

class ZcashOutgoingTransactionRecord: BitcoinOutgoingTransactionRecord {
    let recipients: [TransactionRecipient]
    let isShielding: Bool

    var isResendable: Bool {
        guard failed, !isShielding, to != nil else {
            return false
        }

        return recipients.filter(\.hasAddress).count == 1
    }

    init(token: Token, source: TransactionSource, uid: String, transactionHash: String, transactionIndex: Int, blockHeight: Int?, confirmationsThreshold: Int?, date: Date, fee: Decimal?, failed: Bool,
         lockInfo: TransactionLockInfo?, conflictingHash: String?, showRawTransaction: Bool,
         amount: Decimal, to: String?, sentToSelf: Bool, memo: String? = nil, replaceable: Bool, recipients: [TransactionRecipient], isShielding: Bool)
    {
        self.recipients = recipients
        self.isShielding = isShielding

        super.init(
            token: token,
            source: source,
            uid: uid,
            transactionHash: transactionHash,
            transactionIndex: transactionIndex,
            blockHeight: blockHeight,
            confirmationsThreshold: confirmationsThreshold,
            date: date,
            fee: fee,
            failed: failed,
            lockInfo: lockInfo,
            conflictingHash: conflictingHash,
            showRawTransaction: showRawTransaction,
            amount: amount,
            to: to,
            sentToSelf: sentToSelf,
            memo: memo,
            replaceable: replaceable
        )
    }
}

class ZcashShieldingTransactionRecord: BitcoinTransactionRecord {
    let value: AppValue
    let direction: Direction

    init(token: Token, source: TransactionSource, uid: String, transactionHash: String, transactionIndex: Int, blockHeight: Int?, confirmationsThreshold: Int?, date: Date, fee: Decimal?, failed: Bool,
         lockInfo: TransactionLockInfo?, conflictingHash: String?, showRawTransaction: Bool,
         amount: Decimal, direction: Direction, memo: String? = nil)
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
            lockInfo: lockInfo,
            conflictingHash: conflictingHash,
            showRawTransaction: showRawTransaction,
            memo: memo
        )
    }

    override var mainValue: AppValue? {
        value
    }

    enum Direction {
        case shield, unshield, migrate

        init(direction: ZcashTransactionWrapper.Direction) {
            switch direction {
            case .shield: self = .shield
            case .unshield: self = .unshield
            }
        }

        var txTitle: String {
            switch self {
            case .shield: return "transactions.shield".localized
            case .unshield: return "transactions.unshield".localized
            case .migrate: return "transactions.migrate".localized
            }
        }

        var txSubtitle: String {
            switch self {
            case .shield, .unshield: return "transactions.transfer".localized
            case .migrate: return "transactions.migrate.to_ironwood".localized
            }
        }

        var txIconName: String {
            switch self {
            case .shield: return "shield"
            case .unshield: return "shield_off"
            case .migrate: return "arrow_out"
            }
        }
    }
}
#endif
