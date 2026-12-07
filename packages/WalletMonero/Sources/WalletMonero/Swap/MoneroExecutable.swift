import MarketKit
import MoneroKit
import WalletCore

struct MoneroExecutable: ISwapExecutable {
    let token: Token
    let address: String
    let amount: MoneroSendAmount
    let priority: SendPriority
    let memo: String?
}
