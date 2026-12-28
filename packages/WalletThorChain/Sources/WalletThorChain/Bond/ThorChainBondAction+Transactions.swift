import Foundation
import WalletCore

extension ThorChainBondAction {
    var transactionTexts: TransactionSummary.BondTexts {
        switch self {
        case .bond:
            return TransactionSummary.BondTexts(
                title: title,
                completed: String(localized: "thorchain.transaction.bonded", bundle: .module),
                pending: String(localized: "thorchain.transaction.bonding", bundle: .module),
                failed: String(localized: "thorchain.transaction.bonding_failed", bundle: .module)
            )
        case .unbond:
            return TransactionSummary.BondTexts(
                title: title,
                completed: String(localized: "thorchain.transaction.unbonded", bundle: .module),
                pending: String(localized: "thorchain.transaction.unbonding", bundle: .module),
                failed: String(localized: "thorchain.transaction.unbonding_failed", bundle: .module)
            )
        }
    }
}
