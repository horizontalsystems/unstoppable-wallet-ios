import MarketKit

public struct ZanoExecutable: ISwapExecutable {
    public let token: Token
    public let address: String
    public let amount: ZanoSendAmount
    public let memo: String?
}
