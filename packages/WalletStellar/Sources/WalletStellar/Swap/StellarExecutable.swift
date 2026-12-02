import MarketKit
import WalletCore

struct StellarExecutable: ISwapExecutable {
    let token: Token
    let transactionData: StellarSendHelper.TransactionData
}
