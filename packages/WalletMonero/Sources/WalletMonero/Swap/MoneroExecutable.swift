import MarketKit
import MoneroKit
import WalletCore

public struct MoneroExecutable: ISwapExecutable {
    public let token: Token
    public let address: String
    public let amount: MoneroSendAmount
    public let priority: SendPriority
    public let memo: String?
}
