import BitcoinCore
import MarketKit
import WalletCore

extension UtxoSendHelper {
    static func caution(transactionError: Error, feeToken: Token) -> CautionNew {
        guard let error = transactionError as? BitcoinCoreErrors.SendValueErrors else {
            return CautionNew(.error(transactionError.convertedError.smartDescription))
        }

        switch error {
        case .notEnough:
            return CautionNew(.insufficientFeeBalance(feeToken.coin.code))
        case let .dust(dustAmount):
            return CautionNew(.minimumAmount("\(dustAmount) satoshis"))
        default:
            return CautionNew(title: "Send Info error", text: "Send Info error description", type: .error)
        }
    }
}
